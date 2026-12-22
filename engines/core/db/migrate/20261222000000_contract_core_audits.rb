# frozen_string_literal: true

# Contract phase (BE-22): the expand release copied core_audits into
# core_audit_events, and old containers are gone. Copy any rows a v0.18.0
# container wrote after the expand, then drop the legacy table and trigger.
class ContractCoreAudits < ActiveRecord::Migration[8.1]
  TABLE = "core_audit_events"

  def up
    safety_assured do
      if table_exists?(:core_audits)
        legacy_months_in_use.each { |month| create_month_partition(month) }

        execute <<~SQL
          INSERT INTO #{TABLE} (
            occurred_at, event, outcome, target, viewer_id, request_id, trace_id,
            ip, user_agent_family, created_at, format_version
          )
          SELECT
            c.occurred_at, c.event, c.outcome, c.target, c.viewer_id, c.request_id,
            c.trace_id, c.ip, c.user_agent_family, c.created_at, c.format_version
          FROM core_audits c
          WHERE NOT EXISTS (
            SELECT 1 FROM #{TABLE} e
            WHERE e.occurred_at IS NOT DISTINCT FROM c.occurred_at
              AND e.event IS NOT DISTINCT FROM c.event
              AND e.outcome IS NOT DISTINCT FROM c.outcome
              AND e.target IS NOT DISTINCT FROM c.target
              AND e.viewer_id IS NOT DISTINCT FROM c.viewer_id
              AND e.request_id IS NOT DISTINCT FROM c.request_id
              AND e.trace_id IS NOT DISTINCT FROM c.trace_id
              AND e.ip IS NOT DISTINCT FROM c.ip
              AND e.user_agent_family IS NOT DISTINCT FROM c.user_agent_family
              AND e.created_at IS NOT DISTINCT FROM c.created_at
              AND e.format_version IS NOT DISTINCT FROM c.format_version
          );
        SQL

        execute "DROP TRIGGER IF EXISTS rafelo_core_audits_no_update ON core_audits"
        drop_table :core_audits
      end

      execute "DROP FUNCTION IF EXISTS rafelo_core_audits_append_only()"
    end
  end

  def down
    safety_assured do
      unless table_exists?(:core_audits)
        create_table :core_audits do |t|
          t.datetime :occurred_at, null: false
          t.string :event, null: false
          t.string :outcome, null: false
          t.string :target
          t.string :viewer_id
          t.string :request_id
          t.string :trace_id
          t.string :ip
          t.string :user_agent_family
          t.datetime :created_at, null: false
          t.integer :format_version, null: false, default: 1
        end
        add_index :core_audits, [ :event, :occurred_at ]
        add_index :core_audits, :viewer_id

        execute <<~SQL
          CREATE FUNCTION rafelo_core_audits_append_only() RETURNS trigger AS $$
          BEGIN
            RAISE EXCEPTION 'core_audits is append-only';
          END;
          $$ LANGUAGE plpgsql;

          CREATE TRIGGER rafelo_core_audits_no_update
            BEFORE UPDATE OR DELETE ON core_audits
            FOR EACH ROW EXECUTE FUNCTION rafelo_core_audits_append_only();
        SQL
      end

      restrict_legacy_grants!

      execute <<~SQL
        INSERT INTO core_audits (
          occurred_at, event, outcome, target, viewer_id, request_id, trace_id,
          ip, user_agent_family, created_at, format_version
        )
        SELECT
          e.occurred_at, e.event, e.outcome, e.target, e.viewer_id, e.request_id,
          e.trace_id, e.ip, e.user_agent_family, e.created_at, e.format_version
        FROM #{TABLE} e
        WHERE NOT EXISTS (
          SELECT 1 FROM core_audits c
          WHERE c.occurred_at IS NOT DISTINCT FROM e.occurred_at
            AND c.event IS NOT DISTINCT FROM e.event
            AND c.outcome IS NOT DISTINCT FROM e.outcome
            AND c.target IS NOT DISTINCT FROM e.target
            AND c.viewer_id IS NOT DISTINCT FROM e.viewer_id
            AND c.request_id IS NOT DISTINCT FROM e.request_id
            AND c.trace_id IS NOT DISTINCT FROM e.trace_id
            AND c.ip IS NOT DISTINCT FROM e.ip
            AND c.user_agent_family IS NOT DISTINCT FROM e.user_agent_family
            AND c.created_at IS NOT DISTINCT FROM e.created_at
            AND c.format_version IS NOT DISTINCT FROM e.format_version
        );
      SQL
    end
  end

  private

  # A re-created legacy table inherits the migration role's default DML
  # grants. Copy the current audit table's explicit grants and drop the rest,
  # so the runtime role keeps only SELECT and INSERT on the legacy table too
  # (OPS-08).
  def restrict_legacy_grants!
    execute <<~SQL
      DO $$
      DECLARE
        grantee_name text;
        privilege_name text;
      BEGIN
        REVOKE ALL ON TABLE core_audits FROM PUBLIC;
        FOR grantee_name IN
          SELECT DISTINCT pg_get_userbyid(a.grantee)
          FROM pg_class c
          CROSS JOIN LATERAL aclexplode(c.relacl) AS a
          WHERE c.relname = '#{TABLE}'
            AND c.relnamespace = 'public'::regnamespace
            AND a.grantee <> 0
            AND a.grantee <> c.relowner
        LOOP
          EXECUTE format('REVOKE ALL ON TABLE core_audits FROM %I', grantee_name);
        END LOOP;
        FOR grantee_name, privilege_name IN
          SELECT pg_get_userbyid(a.grantee), a.privilege_type
          FROM pg_class c
          CROSS JOIN LATERAL aclexplode(c.relacl) AS a
          WHERE c.relname = '#{TABLE}'
            AND c.relnamespace = 'public'::regnamespace
            AND a.grantee <> 0
            AND a.grantee <> c.relowner
        LOOP
          EXECUTE format('GRANT %s ON TABLE core_audits TO %I', privilege_name, grantee_name);
        END LOOP;
      END
      $$;
    SQL
  end

  def legacy_months_in_use
    return [] unless table_exists?(:core_audits)

    select_values(<<~SQL).map { |value| Time.zone.parse(value.to_s).beginning_of_month }
      SELECT DISTINCT date_trunc('month', occurred_at) FROM core_audits ORDER BY 1
    SQL
  end

  def create_month_partition(month)
    name = "core_audit_events_#{format("%04d_%02d", month.year, month.month)}"
    execute <<~SQL
      CREATE TABLE IF NOT EXISTS #{name}
        PARTITION OF #{TABLE}
        FOR VALUES FROM ('#{month.to_date.iso8601}') TO ('#{month.next_month.to_date.iso8601}')
    SQL
  end
end
