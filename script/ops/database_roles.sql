-- Two database roles for Rafelo (OPS-08).
--
-- Run once per database as a superuser, with the passwords supplied through
-- psql variables so they never appear in this file:
--
--   psql -v ON_ERROR_STOP=1 \
--     -v runtime_password='...' -v migration_password='...' \
--     -f script/ops/database_roles.sql
--
-- The script is re-runnable. It creates the roles when they are missing,
-- gives the migration role ownership of the tables that already exist (a
-- v0.18.0 database was created by the deploy superuser), and grants the
-- runtime role its DML. Run it before the first `db:prepare` on a fresh
-- database and before the first v0.19.0 deploy on an existing one.
--
-- The migration role owns every table and runs migrations. The runtime role
-- owns none, and on the audit tables it may only INSERT and SELECT.

DO $$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'acme_runtime') THEN
    CREATE ROLE acme_runtime LOGIN;
  END IF;
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'acme_migrator') THEN
    CREATE ROLE acme_migrator LOGIN;
  END IF;
END
$$;

-- CREATE ROLE with LOGIN only creates an unprivileged role. A role that
-- already existed may carry an elevated attribute; clear each one in its own
-- ALTER so a managed admin clears what it may (CREATEROLE) and the failures
-- are reported together. SUPERUSER and BYPASSRLS need a superuser; CREATEDB
-- and REPLICATION need the matching attribute on the actor.
DO $$
DECLARE
  role_name text;
  attributes constant text[] := ARRAY['SUPERUSER', 'CREATEDB', 'CREATEROLE', 'REPLICATION', 'BYPASSRLS'];
  current_attributes boolean[];
  index integer;
  failures text := '';
BEGIN
  FOREACH role_name IN ARRAY ARRAY['acme_runtime', 'acme_migrator']
  LOOP
    SELECT ARRAY[rolsuper, rolcreatedb, rolcreaterole, rolreplication, rolbypassrls]
    INTO current_attributes
    FROM pg_roles
    WHERE rolname = role_name;

    FOR index IN 1..array_length(attributes, 1)
    LOOP
      IF current_attributes[index] THEN
        BEGIN
          EXECUTE format('ALTER ROLE %I NO%s', role_name, attributes[index]);
        EXCEPTION
          WHEN insufficient_privilege THEN
            failures := failures || format('%s on %s; ', attributes[index], role_name);
        END;
      END IF;
    END LOOP;
  END LOOP;

  IF failures <> '' THEN
    RAISE EXCEPTION 'database_roles: a superuser must remove %', rtrim(failures, '; ');
  END IF;
END
$$;

-- The admin that runs this script must be able to SET ROLE acme_migrator to
-- transfer table ownership and set its default privileges. A managed
-- provider's admin is not a superuser; on PostgreSQL 16+ the role that
-- created acme_migrator holds ADMIN OPTION on it, so this grant succeeds.
DO $$
BEGIN
  EXECUTE format('GRANT acme_migrator TO %I', current_user);
EXCEPTION
  WHEN insufficient_privilege THEN
    RAISE EXCEPTION
      'database_roles: % must be a superuser or hold ADMIN OPTION on acme_migrator',
      current_user;
END
$$;

-- A legacy database can be owned by the runtime role, which makes it an
-- implicit member of pg_database_owner without a pg_auth_members row; that
-- owner can drop the database. Move the owner to the migration role.
DO $$
DECLARE
  owner_name text;
BEGIN
  SELECT pg_get_userbyid(datdba) INTO owner_name
  FROM pg_database
  WHERE datname = current_database();

  IF owner_name = 'acme_runtime' THEN
    BEGIN
      EXECUTE format('ALTER DATABASE %I OWNER TO acme_migrator', current_database());
    EXCEPTION
      WHEN insufficient_privilege THEN
        RAISE EXCEPTION
          'database_roles: a superuser or a CREATEDB role must change the owner of % from acme_runtime to acme_migrator',
          current_database();
    END;
  END IF;
END
$$;

ALTER ROLE acme_runtime WITH LOGIN PASSWORD :'runtime_password';
ALTER ROLE acme_migrator WITH LOGIN PASSWORD :'migration_password';

-- The runtime and migration roles must hold no role membership: a
-- predefined role such as pg_read_all_data or pg_execute_server_program
-- would defeat the ownership boundary. Clear every membership; a grant made
-- by another admin needs a superuser and is reported.
DO $$
DECLARE
  role_name text;
  granted text;
  failures text := '';
BEGIN
  FOREACH role_name IN ARRAY ARRAY['acme_runtime', 'acme_migrator']
  LOOP
    FOR granted IN
      SELECT r.rolname
      FROM pg_auth_members m
      JOIN pg_roles r ON r.oid = m.roleid
      WHERE m.member = role_name::regrole
    LOOP
      BEGIN
        EXECUTE format('REVOKE %I FROM %I', granted, role_name);
      EXCEPTION
        WHEN insufficient_privilege THEN
          failures := failures || format('%s from %s; ', granted, role_name);
      END;
    END LOOP;
  END LOOP;

  IF failures <> '' THEN
    RAISE EXCEPTION 'database_roles: a superuser must revoke %', rtrim(failures, '; ');
  END IF;
END
$$;

DO $$
BEGIN
  EXECUTE format(
    'GRANT CONNECT ON DATABASE %I TO acme_runtime, acme_migrator',
    current_database()
  );
END
$$;

GRANT USAGE ON SCHEMA public TO acme_runtime, acme_migrator;

-- The migration role owns the schema and everything it creates.
ALTER SCHEMA public OWNER TO acme_migrator;

-- A database created before PostgreSQL 15 (or upgraded/restored from one)
-- can still grant CREATE on schema public to PUBLIC; the runtime role would
-- then create objects in the schema the migration role uses (OPS-08).
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
REVOKE CREATE ON SCHEMA public FROM acme_runtime;

-- A database created before this script has tables owned by the deploy
-- superuser. Partition creation and migrations need the owner, so hand every
-- existing table and sequence to the migration role before the first
-- `db:prepare` runs under it.
DO $$
DECLARE
  object_kind "char";
  object_name text;
BEGIN
  FOR object_kind, object_name IN
    SELECT c.relkind, c.relname
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind IN ('r', 'p', 'S')
      AND pg_get_userbyid(c.relowner) <> 'acme_migrator'
      -- A serial/identity sequence follows its table's owner; changing it
      -- directly is refused while the dependency exists.
      AND NOT (
        c.relkind = 'S' AND EXISTS (
          SELECT 1 FROM pg_depend d
          WHERE d.classid = 'pg_class'::regclass
            AND d.objid = c.oid
            AND d.refclassid = 'pg_class'::regclass
            AND d.deptype = 'a'
        )
      )
  LOOP
    IF object_kind = 'S' THEN
      EXECUTE format('ALTER SEQUENCE public.%I OWNER TO acme_migrator', object_name);
    ELSE
      EXECUTE format('ALTER TABLE public.%I OWNER TO acme_migrator', object_name);
    END IF;
  END LOOP;
END
$$;

-- Runtime DML outside the audit tables.
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO acme_runtime;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO acme_runtime;

-- Audit tables: append-only through the runtime role. The database trigger
-- is the second guard, so UPDATE/DELETE fail even if a grant is missed. The
-- v0.18.0 release still writes to core_audits during the expand release, so
-- that table gets the same restriction.
DO $$
DECLARE
  table_name text;
BEGIN
  FOR table_name IN
    SELECT c.relname
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind IN ('r', 'p')
      AND (
        c.relname IN ('core_audits', 'core_audit_events')
        OR c.relname ~ '^core_audit_events_'
      )
  LOOP
    EXECUTE format('REVOKE UPDATE, DELETE, TRUNCATE ON public.%I FROM acme_runtime', table_name);
    EXECUTE format('GRANT SELECT, INSERT ON public.%I TO acme_runtime', table_name);
  END LOOP;
END
$$;

-- Future tables and audit partitions created by the migration role. Set the
-- defaults before the first migration so a fresh database needs no second
-- pass; the partition routine narrows the audit tables after each creation.
ALTER DEFAULT PRIVILEGES FOR ROLE acme_migrator IN SCHEMA public
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO acme_runtime;
ALTER DEFAULT PRIVILEGES FOR ROLE acme_migrator IN SCHEMA public
  GRANT USAGE, SELECT ON SEQUENCES TO acme_runtime;
