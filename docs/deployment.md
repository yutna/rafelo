# Deployment

The template ships two Kamal profiles that run the same production image and
code (OPS-06):

| Profile               | File                      | PostgreSQL                                              | Active Storage                                      | Solid Queue                      |
| --------------------- | ------------------------- | ------------------------------------------------------- | --------------------------------------------------- | -------------------------------- |
| Single host (default) | `config/deploy.yml`       | Kamal accessory on a named volume, or a managed service | Disk on the `acme_storage` volume, or S3-compatible | In the web Puma process          |
| Multi host            | `config/deploy.multi.yml` | Managed service shared by every host                    | S3-compatible                                       | Separate `job` role (`bin/jobs`) |

Nothing else is host-local (ARCH-13). Request and job scratch files live in
the container's temporary directories; data lives in PostgreSQL or Active
Storage.

## Docker

The production image is separate from the Dev Container (OPS-09). It runs
Thruster in front of Puma, exposes port 80, and its final stage runs as a
non-root user.

Build and run it locally:

```sh
docker build -t acme .
docker run -d -p 80:80 \
  -e RAILS_MASTER_KEY="$(cat config/credentials/production.key)" \
  -e DB_HOST=host.docker.internal \
  -e DB_USER=acme_runtime \
  -e DB_NAME=acme_production \
  -e ACME_API_BASE_URL=http://host.docker.internal:4000 \
  -e RAILS_HOSTS=localhost \
  --name acme \
  acme
```

The image build sources `.env.ci.production` and uses the committed dummy
credentials with `SECRET_KEY_BASE_DUMMY=1`; it never needs the production key
(BE-08, SEC-12). CI builds the image without pushing it after a throwaway
`rafelo:module` changes the lockfile, on the pull requests that can break the
build and nightly (OPS-06).

## Secrets and configuration

`RAILS_MASTER_KEY` is the app's only `env.secret`. It decrypts
`config/credentials/production.yml.enc`, which holds every production secret:

- `secret_key_base`;
- `active_record_encryption.primary_key`, `deterministic_key`, and
  `key_derivation_salt`;
- `database.password` and `database.migration_password` (the runtime and
  migration roles, OPS-08);
- `aws.access_key_id` and `aws.secret_access_key` for the S3-compatible
  Active Storage service.

Everything else is a clear value in the profile's `env.clear`: upstream base
URLs, hosts, database host/name/users, and the Active Storage service; the
connection pool is computed from `RAILS_MAX_THREADS` in `config/database.yml`
and checked by the BE-21 spec. A missing credential fails boot, not the first sign-in. Create or
edit the production credentials with the production key:

```sh
RAILS_MASTER_KEY=<the production key> bin/rails credentials:edit --environment production
```

The committed file holds placeholder values so the template never ships a
real secret (SEC-07); re-encrypt it with the deployment's real secrets before
the first deploy. The key that encrypts it is the template's local
`config/credentials/production.key`, which is not committed; `config/master.key`
stays for development and test only. An adopter who does not hold the
production key deletes the file and creates a new one with `credentials:edit`.
Put the production key in `.kamal/secrets` through a password manager or the
deploy environment; never commit it. The single-host PostgreSQL accessory also
reads `POSTGRES_PASSWORD` from `.kamal/secrets`.

Create the runtime and migration database roles before the first deploy (the
accessory starts as the `postgres` superuser and creates no application role),
and put their passwords in the `database` credentials above. See
[operations/database-roles.md](operations/database-roles.md) for the grants
and the `psql` command. The entrypoint runs `db:prepare` as the migration role
while the old release still serves (BE-22); the web server and the job role
then connect as the runtime role. The production image installs
`postgresql-client`, because `db:prepare` loads `structure.sql` with `psql`
on the first deploy and on every restore (C2, OPS-06).

The base image is Debian trixie, so the image's `psql` is the 17.x client
while the accessory runs PostgreSQL 18.6. `psql` 17 is used only to load
`structure.sql`; that path works against an 18 server. Do not run `pg_dump` or
`pg_restore` from the application image: a 17 client cannot read a newer
server. Backups and point-in-time restores use pgBackRest 18 on the backup
host, as [operations/backup-restore.md](operations/backup-restore.md) says.

## Single host

1. Edit `config/deploy.yml`: the host, registry, `RAILS_HOSTS`, upstream base
   URL, and the PostgreSQL accessory host.
2. Provide `RAILS_MASTER_KEY` and `POSTGRES_PASSWORD` to `.kamal/secrets`.
3. Prepare the host and boot the database before the app:

   ```sh
   bin/kamal server bootstrap
   bin/kamal accessory boot db
   ```

4. Create the runtime and migration roles now, before any app container can
   run `db:prepare`; use the `psql` command in
   [operations/database-roles.md](operations/database-roles.md) against the
   accessory, through its published port or `bin/kamal accessory exec db`.
   Put the same passwords in the `database` credentials.
5. Deploy:

   ```sh
   bin/kamal setup
   bin/kamal deploy
   ```

`bin/kamal setup` skips the accessory that is already running and boots the
app only after the roles exist. The PostgreSQL accessory image is pinned by
version and digest at the Dev Container's major version. A major upgrade is
planned work (dump and restore, or `pg_upgrade`), never a tag bump. The web
Puma process runs Solid Queue's supervisor because `SOLID_QUEUE_IN_PUMA` is
set.

Useful aliases are defined in the profile:

```sh
bin/kamal console
bin/kamal logs
bin/kamal dbc
```

## Multi host

1. Edit `config/deploy.multi.yml`: the web and job hosts, the load balancer,
   the managed PostgreSQL host, the S3-compatible bucket and region, and
   `RAILS_HOSTS`.
2. Point every host and the load balancer at the managed services.
3. Deploy the profile explicitly:

```sh
bin/kamal -c config/deploy.multi.yml setup
bin/kamal -c config/deploy.multi.yml deploy
bin/kamal -c config/deploy.multi.yml rollback
```

`boot.limit: 1` boots one host at a time, so only the first host's
`db:prepare` runs while the old release still serves (BE-22). The job role
runs `bin/jobs`; the web role has no `SOLID_QUEUE_IN_PUMA` because any value,
including `"false"`, turns the Puma plugin on. Recheck the BE-21 connection
arithmetic after adding hosts, job containers, or a second database.

In front of publicly addressed load balancers, add the balancer's addresses to
`config.action_dispatch.trusted_proxies`; never trust a client-supplied
`X-Forwarded-For` beyond known proxies.

## Preflight

`script/ci/deploy_preflight` runs in `bin/ci` and through the Kamal hook
`.kamal/hooks/pre-deploy` before every deploy, redeploy, and rollback. It
checks every profile: `deploy_timeout`, `boot.limit`, `asset_path`, the app's
only secret, every `.env.ci.production` key in `env.clear` (read with the
Dotenv grammar: indented comments, blank lines, `export`, quotes, CRLF;
substitutions disabled), the non-root final
image stage, no tracked secret file, the pinned PostgreSQL accessory, and the
multi-host job/S3/no-host-volume shape. A tracked secret file is any `.env*`
except `.env.ci.production`, `config/master.key*`, `config/credentials/*.key*`
except the dummy key, `.kamal/secrets*` except `.kamal/secrets.example` and
any `<secrets_path>.example`, and any path under a resolved `secrets_path`
except `<secrets_path>.example`.
It reads the profiles through `Kamal::Configuration`, the gem's own ERB,
alias, overlay and validation reading: besides `config/deploy.yml` and
`config/deploy.multi.yml`, every other `config/deploy*.yml` that Kamal builds
is checked (`service` is present; `image` may be omitted when the registry is
local, because Kamal falls back to `service`). A loaded file that names
`service` is a profile even when Kamal refuses it; a loaded file without
`service` and with Kamal's overlay name is a destination overlay; a dotted
file that fails to load is skipped on discovery (it may be deploy-only ERB)
and is reported when the destination selects it or `-c` names it; a non-dotted
unreadable file is reported. A third profile added for another environment is
covered on the hook and `bin/ci` path without a flag, on the same
`secrets_path` as the documented profiles; `-c FILE` checks exactly one
profile, keeps the documented identity for `./config/deploy.yml`, an absolute
path and a symlink, and is the single-profile route for a profile with its own
`secrets_path`. A loaded profile that names `service` still runs every later
check when Kamal refuses it. A
`config/deploy.<destination>.yml` overlay is merged into its base under
`KAMAL_DESTINATION` before the checks (a malformed overlay, including an
unknown alias or a non-mapping, is reported; an ERB error, including a
`LoadError` or an `exit`, is a preflight message, never a backtrace or a
silent pass). Each profile resolves its own `secrets_path` (missing means
`.kamal/secrets`); the profiles must agree after normalizing `./`, `..` and
symlinks. Roles and hosts come from Kamal's `servers`: a top-level `servers:`
array is the web role, a tagged host (`- 192.168.0.1: experiments`) is one
host in a role list, and a role's `hosts` and a top-level list; a scalar
`hosts:` value is refused because Kamal 2.13's validator requires an array. An
entry Kamal drops (an integer or another non-string, non-mapping value) is
refused, and a `servers` or `env` value of the wrong shape is a preflight
message prefixed `OPS-06/SEC-07`, never an exception. The sources are
`<secrets_path>-common` plus `<secrets_path>` without a destination or
`<secrets_path>.<destination>` with one (for example
`<secrets_path>.production`), each parsed on its own by Dotenv 3.2.0's parser
as Kamal does, with a leading UTF-8 byte-order mark dropped and substitutions
never run: quotes, comments, `export`, CR/CRLF and a malformed `export` behave
as at deploy, and no `$VAR` or `$(...)` is evaluated. Every
`RAILS_MASTER_KEY` assignment in every source and example is checked against
the table's accepted forms: A1 `$RAILS_MASTER_KEY` or
`${RAILS_MASTER_KEY}` unquoted or double-quoted; A2 one listed
password-manager read from `op read`, `bw get`, `pass show`, `security
find-*-password`, `vault kv get`, `aws secretsmanager get-secret-value`,
`gcloud secrets versions access`, `az keyvault secret show`, `doppler secrets
get` or `infisical secrets get` as the whole `$(...)`, optional leading
`VAR=value` assignments and a standard `env` wrapper, no shell syntax, file
reference (`file://`, `@`, `--file`, `--out-file`, `--data-file`, `-output`,
`--f=`, or `--cli-input-json`/`--cli-input-yaml` with a file), expansion or
unbalanced quote; or A3 `kamal secrets extract ITEM` over a `kamal secrets
fetch` assigned earlier in the same file to `NAME`, which the extract reads as
`$NAME` or `${NAME}`, using a Kamal 2.13.0 adapter other than `test` from the
table. Every other value fails with one message naming the file and the
accepted forms, never the value or the line; a single-quoted value is a
literal and fails. The last source that names the key must have a non-empty
value, because the last source wins; the failure names that source and the
resolved source list. When a production key is
available it also compares the production and dummy credential key paths,
printing paths and never values; CI skips that comparison because it never
holds the key. The default `.kamal/secrets.example` is required with the
default path, and a custom `<secrets_path>.example` is checked when present;
the default example beside a custom path is checked when it exists. Both are
checked leniently: each must show `RAILS_MASTER_KEY` with a non-empty value,
and a documentation-only `export` line in it is allowed. A format error names
the path and the rule, never the line.

## Health checks and data

- Point the load balancer or uptime monitor at `/up`; it checks no upstream
  (OPS-05). `/core/ready` adds a PostgreSQL query.
- PostgreSQL holds the BFF data, cache, queue, and cable tables. Back it up
  off the host before taking traffic, and run the monthly restore drill in
  [operations/backup-restore.md](operations/backup-restore.md) (OPS-07).
- Assets are bridged from `/rails/public/vite`, so a tab still running the
  previous release can fetch its chunks during and just after a deploy.

## Release flow

Releases are created from version milestones, not from tag pushes:

1. Update `VERSION` in a pull request, run `bin/rails formats:dump`, and merge
   it. `formats:check` constantizes every job class named by a kept fixture
   folder. A job class is retired before it is deleted: release N keeps the
   class, still able to run, and sets `self.retired = true`; `formats:dump` and
   the check's required list skip it, while older rows still load. Delete the
   class in the release pull request for N+2 (or later), after `formats:dump`
   has pruned `v<N-1>`; deleting it earlier fails `formats:check`, and folders
   are pruned only by `formats:dump` (SEC-16).
2. Move any unfinished work out of the `vX.Y.Z` milestone.
3. Close the milestone. The release workflow tags the default branch and
   creates the GitHub Release with generated notes.

`release-tags` protects `v*` tags from deletion or updates. If you need to fix
a bad tag, disable that ruleset temporarily, fix the tag, and re-enable it.

## Security checklist

- Keep `config/master.key` and `config/credentials/production.key` out of git.
- Set `config.force_ssl = true` and `config.assume_ssl = true` when TLS
  terminates at a proxy.
- Configure `config.hosts` for the production host.
- Keep Dependabot alerts, security updates, secret scanning and CodeQL
  enabled.
- Review the generated CSP before enabling it in production.
