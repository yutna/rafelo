# 13 — Operations

How the application is observed, deployed, backed up, audited, and developed.
A BFF sits on every request path, so when something goes wrong it must say
which side failed: the browser, Rails, or an upstream.

```mermaid
flowchart LR
  User["Browser"] -->|"HTTPS"| KP["kamal-proxy (TLS)"]
  KP --> T["Thruster"]
  T --> P["Puma + Rails (+ Solid Queue processes forked by its Puma plugin)"]
  P --> PG[("PostgreSQL: BFF data, Solid Queue, Cache, Cable")]
  P --> AS[("Active Storage service: exports")]
  P -->|"HTTPS + traceparent"| U["Named upstreams"]
  PG -.->|"WAL archiving + base backups"| B[("Off-host backup storage")]
```

The diagram shows the default single-host profile; OPS-06 describes both
profiles.

## Rules

### OPS-01 — Structured, safe logs (MUST · ADR-25)

Lograge writes one JSON line per request. A single `LogPayload` object builds
it from an allow-list:

- time, request id, trace id, method, path without the query string,
  controller and action, Inertia page name, status;
- duration, database time, SQL query count, upstream call count and total
  upstream time per upstream, props bytes;
- an opaque viewer id and the locale. The opaque id is an HMAC-SHA256 of the
  viewer id, hex, truncated to 16 characters, keyed through
  `Rails.application.key_generator` with a fixed salt; never a plain or
  unsalted hash, which anyone can reverse by hashing candidate ids (a
  12-character SHA-256 prefix of ids up to two million falls in a fraction of
  a second). Jobs use the same helper, so their lines join the request's. The
  log payload spec asserts the logged id is neither the raw id nor its bare
  SHA-256;
- on the line for a CSP report (SEC-05): the effective directive, the blocked
  URI reduced to its origin (or `inline`, `eval`), the document path without
  its query string, the source file's origin and line, and the release.

Never log parameters, props, headers, cookies, tokens, upstream bodies, or
personal data. Background jobs log the same ids so a request can be followed
into the jobs it enqueued (core's job base class carries them, BE-11).

- **What counts as a query.** The SQL query count, here and in the page
  budgets (TS-02), counts `sql.active_record` events except those named
  `SCHEMA` or `TRANSACTION` (`BEGIN`, `COMMIT`, savepoints) and query-cache
  hits (`payload[:cached]`). Active Record 8.1.4.1's own counter skips the
  first two but counts cache hits (`RuntimeRegistry#record`), so core counts
  with one subscriber of its own, which `LogPayload` and the budget matcher
  share. A spec runs one query twice under the query cache inside a
  transaction and expects a count of 1.
- **Lograge everywhere.** Lograge is on in every environment, development and
  test included, with `keep_original_rails_log = false`, so Rails' own
  request lines (which print parameters) never appear and a spec sees the
  line production writes. A log spec sends a request with a token-like
  parameter and a query string and asserts that neither reaches the output.
- **Job arguments are not logged.** Active Job 8.1.4.1 logs a job's
  arguments by default (`log_arguments` defaults to `true`), and they hold
  ids and values this rule keeps out of logs.
  `config.active_job.log_arguments = false` turns it off for
  `ActiveJob::Base`, and a spec asserts `log_arguments?` is false for every
  job class after eager loading, so no job turns it back on.
- **Specs compare keys.** The log payload spec, and every spec of a metric
  (OPS-04), compares each JSON line's keys, or each metric's tags, with this
  allow-list, so a new field fails until it is listed. An assertion that a
  value is absent checks each forbidden value on its own over the whole
  output (TS-05).

### OPS-02 — W3C trace context from end to end (MUST · ADR-25)

- A core Rack middleware, inserted after `ActionDispatch::RequestId`, accepts
  an incoming `traceparent` header or starts a new trace (a random, non-zero
  trace id), and stores the trace id and the sampled bit in the request env.
  It runs before any controller callback, the throttle included (BE-12).
  `Current` (BE-09), the error responder, the exceptions app (CT-06), and the
  log payload (OPS-01) read the trace id there, so a throttled request's
  error page and log line carry the same trace id.
- **Parsing is strict.** The trace id reaches every log line and the error
  page, so only a value that matches W3C Trace Context is accepted:
  `version-traceid-parentid-flags`, all lowercase hex; the version is two
  digits and not `ff`; the trace id is 32 digits and not all zeros; the
  parent id is 16 digits and not all zeros; the flags are any two digits.
  Version `00` ends after the flags; a higher version is read by its first
  four fields when a `-` or the end follows them (the W3C rule for future
  versions). Anything else starts a new trace, and the rejected value is
  never logged or echoed.
- `UpstreamClient` sends `traceparent` on every call to every named upstream,
  so the upstreams' logs join the same trace: version `00`, the request's
  trace id, a new random parent id for each call, and flags `01` when the
  incoming sampled bit was set, otherwise `00`; no other flag bit is passed
  on.
- A request spec sends hostile headers (uppercase hex, version `ff`, an
  all-zero trace id, an all-zero parent id, a short field, a version `00`
  value with a trailing field) and asserts a new trace id each time and that
  the value appears in no log line; a valid header's trace id reaches the
  upstream call with a new parent id and only the sampled bit.
- The trace id appears in every log line and on the error page (SEC-05), which
  makes it the support reference users read out.
- An OpenTelemetry exporter MAY be added later; it needs its own ADR and exact
  version pins.

### OPS-03 — Errors are reported from both sides (MUST · ADR-25)

- **Server.** Every handled and unhandled exception goes through `Rails.error`
  with the request id, trace id, and release tag (the `VERSION` plus the Vite
  digest). One error subscriber forwards to the reporting service; no personal
  data is attached.
- **Client.** `POST /core/client_errors` accepts reports from the page error
  boundary (FE-15), schema parse failures (CT-04), unhandled promise
  rejections, and `window` `error` events (an error thrown outside React,
  for example in an event handler or a timer). It requires the
  `X-CSRF-Token` header (SEC-05), is rate-limited
  per IP and per session as two limits with distinct names (BE-12; one
  combined key would let a new session reset the IP cap), rejects bodies over
  a small limit (for example 8 KB) in a core Rack middleware before Rails
  parses them (BE-12),
  keeps only message, stack, page name, path without its query string,
  release, request id, and trace id (the ids from `trace`, CT-01, so a report
  joins the server's log lines), and scrubs every kept text field (below).
  The ids are kept only in their own formats (a trace id as OPS-02 parses
  it), and `release` only in the shape of the asset version (CT-12; 40
  lowercase hex characters with vite_ruby 3.11.1, whose digest is a SHA-1);
  anything else is stored as `unknown`. The client's `release` is the digest
  part of the server's release tag, so client and server reports join on it.
  The endpoint spec asserts the scrubbed path, both ids, and a forged
  `release`.
- **What the reporter sends.** The client reporter (FE-15) builds each field
  from a fixed source and bounds it before sending: the message cut to 1,000
  characters and the stack to 4,000, the path from `location.pathname` (never
  `location.href`, which carries the query and fragment), and `release` from
  the Inertia page `version` (CT-12). A rejection whose reason is not an
  `Error` is reported with a fixed message and no stack, never serialized:
  the reason can be any value, a response body or the viewer's data
  included. Reports are sent with `keepalive: true`, so a report survives the
  navigation that often follows an error. Reporter tests: a 50 KB message
  produces a body under the endpoint's cap; a `window` `error` event and a
  rejection with a non-`Error` reason each send one report, the second with
  the fixed message.
- **Scrubbing.** Every kept text field, the path and the page name included,
  is scrubbed before it is logged or forwarded. Each match becomes
  `[FILTERED]`: `Bearer` and the credential after it, a JWT (three base64url
  segments joined by dots, the first starting with `eyJ`), an email address,
  and any run of 32 or more base64url characters (`[A-Za-z0-9_-]`), which
  covers opaque tokens and session ids. The scrubber then cuts the message to
  1,000 characters and the stack to 4,000 again, because a report need not
  come from the reporter. The scrubber spec has one row per class and one
  per cut.

### OPS-04 — Measure what matters for a BFF (SHOULD · ADR-25)

Derive these from logs or instrumentation, per page, per upstream, and per
gateway:

- request rate and latency (p50, p95, p99), and error rate by catalog code;
- upstream latency and error rate per upstream and per gateway, and the
  upstream call count per request;
- circuit-breaker state and open count per upstream, and calls refused by its
  bulkhead (BE-05);
- token refreshes and refresh failures;
- grants that `PermissionSet` drops as malformed (BE-03);
- CSP reports per directive and blocked origin (SEC-05);
- job queue latency and failures;
- database connection-pool waits: how often and how long a checkout had to
  wait (BE-21);
- the dead-tuple ratio of the busiest tables (`core_sessions`,
  `core_idempotency_keys`, Solid Queue's), which shows whether vacuum keeps
  up, and the share of HOT updates on `core_sessions`, which shows whether
  its `fillfactor` leaves enough room (SEC-08).

Alert when the upstream error ratio rises, a circuit opens, p95 latency
exceeds a p95 target the app states, refresh failures spike, pool waits
appear under normal load, or the job backlog grows.

`/core/metrics` is a scrape endpoint for the internal network, not the public
edge: core answers `404` unless `ActionDispatch::RemoteIp` resolved the caller
to a loopback, private, or link-local address — and `404` when a forwarded
address is present but does not resolve to a client — and keeps its per-IP
throttle (BE-12). The monitoring system scrapes each process and aggregates
the per-process series; the app pushes no metrics to a second store (ARCH-13).

### OPS-05 — Liveness never depends on an upstream (MUST · ADR-25)

- `/up` stays Rails' default liveness check: it proves the app booted and
  checks no dependency. Kamal's deploy health check uses it.
- `/core/ready` adds a trivial PostgreSQL query for monitors that need it.
- Neither calls an upstream: if they did, an upstream outage would make the
  proxy restart a healthy Rails app in a loop. Upstream reachability and
  circuit-breaker state are metrics and alerts (OPS-04), not health checks.

### OPS-06 — Two deployment profiles with Kamal (MUST · ADR-10, ADR-26)

The same image and the same code run in both profiles, because nothing is
host-local (ARCH-13): data lives in PostgreSQL, files in an Active Storage
service, and local disk holds only request and job temp files.

| | Single host (default) | Multi-host |
| --- | --- | --- |
| App | Kamal deploys one image to one host | Kamal deploys the same image to several hosts behind a load balancer |
| PostgreSQL | a Kamal accessory on a persistent volume, or a managed service | a managed service |
| Active Storage | a Disk service on a persistent volume, or an S3-compatible service | an S3-compatible service |
| Scaling | vertical | more hosts; recheck BE-21 |

```mermaid
flowchart LR
  User["Browser"] -->|"HTTPS"| LB["Load balancer (TLS)"]
  LB --> H1["Host 1: kamal-proxy, Thruster, Puma + Rails"]
  LB --> H2["Host 2: kamal-proxy, Thruster, Puma + Rails"]
  H1 --> PG[("Managed PostgreSQL")]
  H2 --> PG
  H1 --> S3[("S3-compatible Active Storage")]
  H2 --> S3
```

- Thruster runs in front of Puma for compression, asset caching, and
  efficient file serving; kamal-proxy terminates TLS, or a load balancer in
  front of it does.
- The PostgreSQL accessory image is pinned by version and digest, at the same
  major version as the Dev Container (OPS-09). A major upgrade is planned work
  (dump and restore, or `pg_upgrade`), never a tag bump.
- Solid Queue starts with Puma: its Puma plugin forks a supervisor, which
  forks the workers and dispatchers, and the scheduler when recurring tasks
  are configured, each a process with its own connection pool (BE-21 counts
  them). Move Solid Queue to a separate `job` role when job
  load starts to affect request latency. The Rails-generated `config/puma.rb`
  loads the plugin with `plugin :solid_queue if ENV["SOLID_QUEUE_IN_PUMA"]`
  and the generated `config/deploy.yml` sets `SOLID_QUEUE_IN_PUMA: true`. Any
  value turns the plugin on, `"false"` included, so the move deletes the
  variable from the web role's `env`; otherwise both roles run a supervisor.
  Solid Queue, Cache, and Cable share
  the primary database by default; ADR-10 names the trigger for giving them
  their own databases (measured queue or cache load on the primary), and the
  BE-21 arithmetic is checked again after a split.
- During a deploy, the old and new containers run side by side against the
  same database. So migrations are expand-and-contract (BE-22), stored formats
  are readable by both releases (SEC-16), contract changes are additive
  (CT-12), and jobs are idempotent (BE-11).
- **Asset bridging.** `asset_path` in `config/deploy.yml` points at the Vite
  output directory inside the image, so a tab still running the previous
  release can load its lazily imported chunks during and just after a deploy,
  until its next visit reloads the page (CT-12). With vite_ruby's defaults
  (`publicDir: public`, `publicOutputDir: vite`) and the `/rails` working
  directory of the Rails-generated Dockerfile, that is `/rails/public/vite`.
  The Rails-generated `config/deploy.yml` sets `asset_path: /rails/public/assets`,
  Propshaft's output, which holds no Vite chunk; the application template
  rewrites it, and `script/ci/deploy_preflight` fails on any other value.
  Kamal 2.12.0 fills the volume with the new release's files first and then
  adds the old release's without overwriting (`cp -rnT`), so the new
  `.vite/manifest.json` wins. Bridging relies on fingerprinted file names,
  which the Vite build produces.
- In the multi-host profile, hosts switch one after another
  (`boot: limit: 1`, BE-22), so a page served by an updated host may request
  a new chunk from a host that has not switched yet. Kamal 2.12.0 closes that
  gap: before it boots any host, it extracts the new release's assets on
  every app host and copies them, without overwriting, into the volume the
  running old container serves as well as into the new one. An old host
  therefore already serves the new chunks, and its own manifest stays in
  place.
- Rate limits and audit records rely on `request.remote_ip`. Behind kamal-proxy
  on the Docker network, Rails' default trusted proxy ranges already apply. If
  a load balancer with public addresses sits in front, add it to
  `config.action_dispatch.trusted_proxies`; never trust a client-supplied
  `X-Forwarded-For` beyond known proxies.
- Production secrets are Rails encrypted credentials (BE-08):
  `config/credentials/production.yml.enc` is committed encrypted, and its key
  is the one secret Kamal delivers. `.kamal/secrets` fetches it from a
  password manager or the deploy environment, never from the repository, and
  `config/deploy.yml` lists `RAILS_MASTER_KEY` as the app's only `env.secret`;
  every other app environment variable is a clear value. Production reads
  `secret_key_base`, the Active Record encryption keys, and every other secret
  from the credentials through typed configuration at boot, so a missing
  encryption key fails boot instead of the first sign-in (Active Record
  raises only when the key is first read). Changing a secret is a commit of
  the re-encrypted file followed by a deploy; rotating the key re-encrypts
  the file and replaces the password manager entry in the same release. The template never ships its own encrypted
  file, whose key the adopter does not have: it writes an empty
  `config/credentials/production.yml.enc` for the new app, encrypted with a
  key it generates and does not commit. The adopter fills it before the first
  deploy; the preflight fails until it holds every key the dummy credentials
  hold.
- `script/ci/deploy_preflight` runs in CI (a `bin/ci` step,
  `09_enforcement.md`) and before every deploy, from the Kamal hook
  `.kamal/hooks/pre-deploy`, which Kamal 2.12.0 runs with the secrets before
  `deploy`, `redeploy`, and `rollback` boot anything. It checks the deploy
  profiles as Kamal reads them, the secrets sources and examples, the tracked
  secret files, `.env.ci.production`, the image user, and, before a deploy,
  the production credentials. Its complete behaviour, with one canary for each
  case, is the table "Deploy preflight cases" at the end of this rule.
- **The image is built on pull requests.** A CI job builds the production
  image without pushing it, after `rafelo:module` has created a throwaway module,
  with `BUNDLE_FROZEN=false` because the new engine changes `Gemfile.lock`
  (the second exception to the frozen bundle, after generator smoke, GEN-04),
  on pull requests that change the `Dockerfile`, `.dockerignore`, `Gemfile`,
  `Gemfile.lock`, `package.json`, `package-lock.json` (the image runs `npm ci`
  and the Vite build), any gemspec, `.env.ci.production`, the dummy
  credentials, `.ruby-version`, `app/`, `engines/*/app/`, `engines/*/lib/`,
  `engines/*/config/`, `engines/*/db/`, `lib/`, `db/`, `Rakefile`,
  `script/ops/`, the production boot
  (`config/application.rb`, `config/boot.rb`, `config/environment.rb`,
  `config/environments/production.rb`, `config/database.yml`,
  `config/storage.yml`, `config/initializers/**`, `config/puma.rb`,
  `config/routes.rb`, `config.ru`, `config/core.yml`, `config/upstreams.yml`,
  `config/budgets.yml`, `config/flags.yml`, `config/cache.yml`,
  `config/cable.yml`, `config/queue.yml`, `config/recurring.yml`,
  `config/locales.yml`, `config/locales/**`, `config/vite.json`,
  `bin/docker-entrypoint`, `bin/rails`, `bin/thrust`), or
  `.github/workflows/ci.yml`, and nightly. After creating the runtime and migration roles with
  `script/ops/database_roles.sql`, it boots the image through its default
  `./bin/thrust ./bin/rails server` as the runtime role, with the Solid Queue
  plugin, so the entrypoint's `db:prepare` and partition task run before
  `/up` answers and the queue supervisor starts. Otherwise the image build
  that BE-08 and SEC-12 rely on would first run at deploy.
  Engines are path gems, so the `Dockerfile` copies every engine's gemspec and
  the files those gemspecs load (such as `lib/acme/<engine>/version.rb`)
  before `bundle install`; Rails' generated `Dockerfile` copies only the
  `Gemfile` and the lockfile at that point, and Bundler then fails in
  deployment mode. This job needs Docker on the runner, so, like the job that
  builds the Dev Container image, it does not run in that prebuilt image
  (09_enforcement.md).
- Move from one host to several when vertical scaling no longer carries the
  load, or when the service needs failover to another machine. The move
  changes configuration only: hosts, the load balancer, the database, the
  Active Storage service, `boot: limit: 1` (BE-22), and the BE-21 numbers.

#### Deploy preflight cases (OPS-06, SEC-07)

This table is the complete behaviour of `script/ci/deploy_preflight` (owner
decision 2026-12-12, #2396). The guard mirrors Kamal 2.12.0. It checks every
`config/deploy*.yml` both the way Kamal reads it alone and the way Kamal merges
it as a destination overlay, and it accepts every secret form the shell accepts
that does not read a key file. Each row gives the input shape, the result, the
source of that result, and its canary in `script/ci/deploy_preflight_canary`.
"new" marks a canary that the redesign adds. A change to the preflight changes
a row first, in a spec pull request that the spec owner approves, and then the
code (implementation protocol section 5). A finding that matches no row is a
missing row. A finding that matches a boundary row (B) is closed as not
planned and cites the row.

Kamal sources are files under `lib/kamal/` in the kamal 2.12.0 gem:
`configuration.rb` (`load_raw_config`, `destination_config_file`,
`load_config_file`), `cli/main.rb` (`run_hook "pre-deploy", secrets: true`),
`commands/hook.rb`, `tags.rb`, `secrets.rb`, and
`secrets/dotenv/inline_command_substitution.rb`.

Where and how it runs:

| #   | Input                                                                                     | Result                                                                                                                                                                                                                                                                                     | Source                                                    | Canary                                                                                                                                                         |
| --- | ----------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ | --------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| R1  | `bin/ci`, or any run without `--deploy`                                                   | Checks every profile of rows F1–F8 with no destination. The deploy-only checks (K5, C2–C4) are skipped.                                                                                                                                                                                    | OPS-06; `09_enforcement.md` OPS-06 row                    | "valid profiles"                                                                                                                                               |
| R2  | The Kamal hook `.kamal/hooks/pre-deploy`, which runs `script/ci/deploy_preflight --deploy` | Kamal runs the hook for `deploy`, `redeploy` and `rollback` before anything boots. By then it has loaded the selected config file and its destination file, and resolved the secrets. The hook gets `KAMAL_DESTINATION`, `KAMAL_SERVICE`, `KAMAL_HOSTS` and every resolved secret, never the `-c` path. | `cli/main.rb`, `commands/hook.rb`, `tags.rb`              | the hook path with a valid and a broken destination overlay (inline)                                                                                           |
| R3  | The hook file is missing or not executable                                                | Fail.                                                                                                                                                                                                                                                                                      | OPS-06                                                    | "missing pre-deploy hook"                                                                                                                                      |
| R4  | `-c FILE`                                                                                 | Checks exactly that profile, merged with `FILE.<destination>.yml` when `KAMAL_DESTINATION` is set. A `./`, absolute or symlinked spelling of a documented profile keeps its identity and its checks. A missing or invalid file is reported. A profile with its own `secrets_path` passes here (X2). | `cli/base.rb` (`-c`); `configuration.rb`                  | "the documented single profile through -c", "a third profile with a custom secrets_path", "a third profile checks its own secrets example", "an unknown profile", "the single-host volume check through ./", "the single-host volume check through an absolute path", "the single-host volume check through a symlink" |
| R5  | `--root DIR`                                                                              | Runs with DIR as the app root.                                                                                                                                                                                                                                                             | template                                                  | "the --root option with the inspected count"                                                                                                                   |
| R6  | A `$(...)`, backtick or `$VAR` in a secrets source or an example                          | Never evaluated. The guard is static, so CI never runs a deploy secret command.                                                                                                                                                                                                            | SEC-07                                                    | "a command substitution in the example", "a command substitution in a secrets source"                                                                          |
| R7  | Any run                                                                                   | Prints `checked=N tracked_paths` on success and on failure, plus `errors=` on failure. An empty root prints `checked=0` and fails.                                                                                                                                                         | TS-07                                                     | "valid profiles print the inspected count", "a conditional case is counted" (the counter), the failure count and the empty root (inline)                                                                     |
| R8  | A profile that Kamal refuses, or that fails one check                                     | Every later check still runs on every profile, so one finding never hides another.                                                                                                                                                                                                         | OPS-06 (#1816)                                            | the dotted profile with a dropped host and a second violation, on the direct and the hook path (inline)                                                       |

Which files are profiles, and how each is read (Kamal reads `-c FILE`, by
default `config/deploy.yml`, and with `-d <name>` merges
`FILE.sub_ext(".<name>.yml")` into it):

| #   | Input                                                                                                    | Result                                                                                                                                                                                                                                                                                                                                                                  | Source                                                          | Canary                                                                                                                                                                                                                         |
| --- | -------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| F1 | `config/deploy.yml` | The documented single-host profile. It is always checked alone, with no destination. It is also checked merged with each of its overlays (F3) on discovery, and with `config/deploy.<d>.yml` under `KAMAL_DESTINATION=<d>` when that file exists. | `configuration.rb` | "valid profiles" |
| F2 | `config/deploy.multi.yml` | The documented multi-host profile, deployed with `-c` (`docs/deployment.md`). It is always a profile. Kamal would read it as the `multi` destination overlay of `config/deploy.yml` under `-d multi`, but the guard never reads it that way. Otherwise as F1, with its own overlays. | `configuration.rb`; `docs/deployment.md` | "valid profiles", "a multi-host destination overlay passes on discovery" |
| F3 | A dotted file `<base>.<d>.yml` in `config/`, where `<base>.yml` is a profile of F1, F2 or F7: `config/deploy.staging.yml`, `config/deploy.multi.staging.yml`, `config/deploy-eu.staging.yml` | The `<d>` destination overlay of `<base>.yml`, as `kamal -c <base>.yml -d <d>` reads it. It is merged into its base, with `KAMAL_DESTINATION=<d>` during ERB, and every generic check runs on the merged view. Messages name the overlay. | `configuration.rb` (`destination_config_file`, `sub_ext`) | "a service-renaming destination overlay passes on discovery", "a destination overlay that changes env.secret fails on its merged view", "a partial destination overlay is not a profile"; new: a partial `config/deploy-eu.staging.yml` over a complete `config/deploy-eu.yml` passes on discovery |
| F4 | A dotted file that fits more than one base: `config/deploy.multi.staging.yml` fits `config/deploy.multi.yml` and `config/deploy.yml` | The longest base that exists wins. Kamal accepts both readings (`-c config/deploy.multi.yml -d staging`, or `-d multi.staging`); the guard checks only the longest. | `configuration.rb` (`sub_ext`) | "a multi-host destination overlay passes on discovery" |
| F5 | An overlay of F3 that builds alone: `Kamal::Configuration` loads and validates it as `-c FILE` would | It is also checked alone, under its own file name, with every generic check (P1–P10). A key it omits is not filled from the base (#2396). | `cli/base.rb` (`-c`); `configuration.rb` | "a complete dotted profile with scalar servers", "a complete dotted profile with scalar hosts"; new: a complete dotted profile without `deploy_timeout` passes merged and fails alone (#2396) |
| F6 | An overlay of F3 that does not build alone: a partial overlay, such as `service` and one host | Checked only merged. It is never refused for a key that its base provides. | `configuration.rb` | "a service-renaming destination overlay passes on discovery", "a partial destination overlay is not a profile" |
| F7 | Any other `config/deploy*.yml`: a file that is not an overlay under F3, such as `config/deploy-staging.yml` | A profile of its own, which Kamal reads only through `-c`. It is checked alone with every generic check, and it is the base of its own overlays (F3). | `cli/base.rb` (`-c`) | "a third profile is discovered without -c", "a third profile's env.secret is checked without -c", "a local-registry profile without image is discovered" |
| F8  | `config/deploy.single-host.yml` or `config/deploy.multi-host.yml`                                         | Not a documented profile. It keeps its own name and gets the generic checks only; F3 and F5 apply.                                                                                                                                                                                                                                                                      | template (#2372)                                                | "a discovered deploy.single-host.yml keeps its own name and generic checks"                                                                                                                                                    |
| F9 | `config/deploy.<name>.yml` while `config/deploy.yml` is missing | The overlay adds no error. The documented profile reports its own missing file (L1). | template | new |
| F10 | `KAMAL_DESTINATION=<d>` without `-c`, and no profile of F1, F2 or F7 has its `<d>` overlay               | Fail, naming each missing overlay (`config/deploy.<d>.yml is missing`). Kamal loaded the deployed file together with its `<d>` overlay, so the deployed file is not under `config/deploy*.yml`, and the guard cannot check it. Keep deploy profiles under `config/` (B1).                                                                                                                                                                  | `configuration.rb` (`load_config_file` raises before any hook)  | "a missing destination overlay"                                                                                                                                                                                                |
| F11 | `KAMAL_DESTINATION=<d>` without `-c`; one profile has its `<d>` overlay and another does not              | Not reported. The profile without the overlay is checked alone. Kamal refuses a missing overlay of the selected file before any hook runs, so the deployed file is one that has its overlay (#2397).                                                                                                                                                                   | `configuration.rb` (`load_config_file`)                         | new: the hook path of `-c config/deploy.multi.yml -d staging` with only `config/deploy.multi.staging.yml` passes (#2397)                                                                                                        |
| F12 | `-c FILE` with `KAMAL_DESTINATION=<d>` and no `FILE.<d>.yml`                                              | Fail, as Kamal does.                                                                                                                                                                                                                                                                                                                                                    | `configuration.rb` (`load_config_file`)                         | the missing `-c` destination overlay (inline)                                                                                                                                                                                  |

Loading and ERB:

| #   | Input                                                                                                        | Result                                                                                                                                                                        | Source                                       | Canary                                                                                                                                                                                                                                         |
| --- | ------------------------------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| L1  | A missing documented profile; invalid YAML, a non-mapping or an unknown alias in any profile or overlay that has no ERB | Reported with the file and the reading (alone, or merged with its destination). Never a backtrace.                                                                       | `configuration.rb` (`load_config_file`)      | "a malformed destination overlay", "an overlay with an undefined alias", "a list overlay", "a malformed non-dotted profile", "an ERB-free malformed dotted overlay is reported on discovery"                                                     |
| L2  | In CI, a dotted file that contains ERB (`<%`) and fails to load                                              | Skipped on discovery, because its ERB may need deploy-time variables. It is checked when the hook's destination selects it.                                                  | template (#2355, correction of 2026-12-11T11:20Z) | "a deploy-only ERB overlay with the destination unset"; new: a selected deploy-only ERB overlay that breaks a rule fails on its destination (#2451)                                                                                                                                                                                         |
| L3  | An ERB error in a profile: an exception, `LoadError`, `exit`, `KeyError` or `NoMethodError`                  | A preflight message naming the file, never a backtrace or a silent pass.                                                                                                      | `configuration.rb` (`ERB.new(...).result`)   | "an ERB error in the deploy profile", "a LoadError in the deploy ERB", "an exit 0 in the deploy ERB", "a KeyError in the deploy ERB", "a NoMethodError in the deploy ERB"                                                                     |
| L4 | In CI, ERB that fails only because an `ENV.fetch` without a default names an unset variable | Retried with a placeholder for exactly that kind of lookup. `ENV[...]`, `key?`, a set variable, and a `fetch` with a default or a block read the real environment, so the rest of the file renders as it would at deploy (#2411). A deploy-only value in `env.clear` or `image` passes, and every structural check still runs. | template | "ERB values in the deploy profile", "an ERB env.clear value in the deploy profile", "a deploy-only ERB env value passes in CI", "a deploy-only ERB image passes in CI"; new: `deploy_timeout: <%= ENV["DEPLOY_TIMEOUT"] \|\| 120 %>` beside a deploy-only `ENV.fetch` passes; a set variable keeps its value, proven by a set invalid value that fails (`DEPLOY_TIMEOUT=0`, #2411) |
| L5  | The placeholder of L4 in `secrets_path`, `asset_path` or `env.secret`                                         | Fail in CI: CI must know which secrets file to scan, and these two values fail closed.                                                                                       | SEC-07, CT-12                                | "a deploy-only ERB secrets_path fails in CI", "a deploy-only ERB asset_path fails in CI", "a deploy-only ERB env.secret fails in CI", "a tracked secret under an ERB secrets_path"                                                            |
| L6  | At deploy, ERB that needs a variable that is missing                                                         | Fail. A deploy gets no placeholder.                                                                                                                                           | OPS-06                                       | "a deploy-only ERB env value still fails without the variable at deploy"                                                                                                                                                                       |

Checks on each profile and each merged view. P1–P10 are the generic checks and apply to every profile and every merged view. P11 and P12 apply only to the documented profile itself, never to a destination view, because a destination overlay may rename `service`, add a server or override another key:

| #   | Input                                                                                                                                                         | Result                                                                                                                                                                                                         | Source                          | Canary                                                                                                                                                                                                                                                                                                                                                          |
| --- | ------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| P1  | No `service`                                                                                                                                                  | Fail.                                                                                                                                                                                                          | `configuration.rb` (validation) | new                                                                                                                                                                                                                                                                                                                                                             |
| P2  | No `image` after Kamal's fallback to `service` for a local registry                                                                                          | Fail. With a local registry and no `image`, the profile passes.                                                                                                                                               | `configuration.rb`              | "a local-registry profile without image is discovered", "a local-registry profile without image through -c"                                                                                                                                                                                                                                                   |
| P3  | `deploy_timeout` missing, or not a positive integer                                                                                                           | Fail. Kamal's 30-second default interrupts a longer boot-time migration.                                                                                                                                      | BE-22                           | "missing deploy_timeout"                                                                                                                                                                                                                                                                                                                                        |
| P4  | `asset_path` other than `/rails/public/vite`                                                                                                                  | Fail.                                                                                                                                                                                                          | CT-12                           | "generated asset_path"                                                                                                                                                                                                                                                                                                                                          |
| P5  | No positive `proxy.buffering.max_request_body`                                                                                                                | Fail.                                                                                                                                                                                                          | OPS-06                          | new                                                                                                                                                                                                                                                                                                                                                             |
| P6  | `env` that is not a mapping; `env.secret` other than the list `[RAILS_MASTER_KEY]`; no `env.clear`; an `env.clear` without a key of `.env.ci.production`    | Fail.                                                                                                                                                                                                          | SEC-07, OPS-06                  | "a scalar env", "a scalar env.secret", "a scalar env.clear", "an env.clear missing a required key", "second app env.secret", ".env.ci.production key missing from env.clear", "a destination overlay changes env.secret"                                                                                                                                      |
| P7  | `SECRET_KEY_BASE` or `SECRET_KEY_BASE_DUMMY` named by a key or value of the rendered view, or anywhere in a profile file's raw text outside a YAML comment, ERB code included | Fail. The raw scan reads every `config/deploy*.yml` and, on a `-c FILE` run, `FILE` and its destination overlay wherever they lie (#2443). A YAML comment does not count: a line whose first non-blank character is `#`, or the rest of a line after a ` #` outside quotes and outside an ERB tag (#1836).                     | OPS-06                          | "config/deploy.yml names SECRET_KEY_BASE", "config/deploy.yml names SECRET_KEY_BASE_DUMMY", "a comment naming SECRET_KEY_BASE passes"; new: a renamed key whose ERB reads `ENV["SECRET_KEY_BASE"]` fails (#1836), and so does `ENV.fetch("SECRET_KEY_BASE", "x")` (#2439); a `-c` file outside `config/deploy*.yml` whose ERB fetches `SECRET_KEY_BASE` with a default fails (#2443)                                                                                                                                              |
| P8  | The shape of `servers`                                                                                                                                        | As Kamal 2.12's validator. Accepted: a top-level list is the web role; a tagged host (`- 192.168.0.1: experiments`); a role's `hosts`. Refused: a scalar `servers`, a scalar role, a role hash without `hosts`, a scalar `hosts`, a non-string host, a host mapping with two keys. The message starts with `OPS-06/SEC-07`; it is never an exception. | Kamal validator (`validate_servers!`) | "a top-level servers array", "a tagged host in a role list", "a tagged host in a role's hosts", "a tagged host in a top-level servers list", "a scalar servers value", "a scalar servers role", "a servers role hash without hosts", "a scalar hosts value", "a non-string host", "a non-string host in a top-level servers list", "a host mapping with two keys" |
| P9  | More than one host, and `boot.limit` is not `1`                                                                                                               | Fail.                                                                                                                                                                                                          | BE-22                           | "multi-host without boot.limit: 1"                                                                                                                                                                                                                                                                                                                              |
| P10 | `ACTIVE_STORAGE_SERVICE` other than `local` or `amazon`                                                                                                       | Fail.                                                                                                                                                                                                          | OPS-06                          | new                                                                                                                                                                                                                                                                                                                                                             |
| P11 | The single-host profile: `config/deploy.yml` alone, never a destination view | It must list exactly one host, set `ACTIVE_STORAGE_SERVICE: local`, and mount the `/rails/storage` volume. It must run a PostgreSQL accessory pinned to a version and a digest, whose major matches the Dev Container. The secrets sources must hold the accessory's `env.secret` names, or the example must when no source exists. | OPS-06, ADR-10 | "two tagged hosts in the single-host profile", "unpinned PostgreSQL accessory"; new: the Dev Container major; the accessory secrets; a staging overlay of the single-host profile with `ACTIVE_STORAGE_SERVICE: amazon` and no accessory passes in CI, on the hook path, and through `-c config/deploy.yml` with `KAMAL_DESTINATION=staging` (#2451) |
| P12 | The multi-host profile: `config/deploy.multi.yml` alone, never a destination view | It must list more than one host, set `ACTIVE_STORAGE_SERVICE: amazon`, have no `volumes` and no `accessories`, run a `job` role with `cmd: bin/jobs`, and leave `SOLID_QUEUE_IN_PUMA` out. | OPS-06, BE-21 | "multi-host with SOLID_QUEUE_IN_PUMA", "multi-host with Disk Active Storage", "multi-host without a job role" |

Across profiles:

| #   | Input                                                                                    | Result                                                                                                                                                                                                                                                                                                                                                                      | Source                                                  | Canary                                                                                                                                                                                                                                                                                                                                              |
| --- | ---------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| X1  | `config/deploy.yml` and `config/deploy.multi.yml`, each alone                             | They must agree on `service`, `deploy_timeout`, `asset_path`, the effective `image` (compared only when both build) and `builder.arch`. Destination views are never compared: an overlay may rename `service` or change any of these keys, as Kamal allows (#2382).                                                                                                          | template rule since #334; spec-owner reading (defining: the comparison was never in the spec), under the scope decided on 2026-12-12 (#2396)     | "profiles with different images"; new: under `KAMAL_DESTINATION=staging`, a single-host overlay that renames `service` passes, directly and on the hook path (#2382)                                                                                                                                                                                                              |
| X2  | `secrets_path` across every profile and view                                              | All must resolve to one path after `./`, `..` and symlinks are resolved. A profile without the key uses `.kamal/secrets`. Two paths fail on discovery; a profile with its own path passes only through `-c` (R4).                                                                                                                                                           | OPS-06 (#2359)                                          | "a ./-spelled secrets_path matches the default", "a custom secrets_path on both profiles", "a custom secrets_path only on the single-host profile", "a custom secrets_path only on the multi-host profile", "an explicit different secrets_path per profile", "a discovered third profile with its own secrets_path", "a destination overlay secrets_path on one profile", "a destination overlay secrets_path" |

Secrets sources:

| #   | Input                                                                                                                         | Result                                                                                                                                                                                         | Source                                         | Canary                                                                                                                                                                                                                                                                                                                                                                                                            |
| --- | ----------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| K1  | The source files                                                                                                              | `<secrets_path>-common`, then `<secrets_path>`, or `<secrets_path>.<d>` under a destination. A later file wins for each key.                                                                  | `secrets.rb` (`secrets_filenames`, `merge!`)   | "a split .kamal/secrets-common and .kamal/secrets", "a split .kamal/secrets-common and destination source", "a destination secrets file", "a destination secrets file at deploy", "a custom secrets_path at deploy"                                                                                                                                                                                               |
| K2  | The grammar                                                                                                                   | Dotenv, as Kamal parses it: quotes, comments, `export`, CR and CRLF. Substitutions are disabled (R6).                                                                                         | `secrets.rb` (`Dotenv.parse`)                  | "a CR-only secrets file", "an export with no value after an assignment"                                                                                                                                                                                                                                                                                                                                         |
| K3  | Invalid UTF-8; a bare `export KEY` without an assignment of the same key                                                     | Fail. The message names the path and the rule, never the line, because a comment on that line can hold a secret.                                                                                | Dotenv                                         | "a secrets file with invalid UTF-8", a bare `export` with a comment refused without echoing the comment (inline), "an export-only RAILS_MASTER_KEY", "an export-only accessory secret"                                                                                                                                                                                                                                                                                                        |
| K4  | The last source that names `RAILS_MASTER_KEY` has an empty value (after quote removal; an inline comment is not a value), or no source names it | Fail. The message names that source and every resolved source.                                                                                                                    | `secrets.rb` (the last source wins)            | "the last source names an empty RAILS_MASTER_KEY", "a destination source with an empty RAILS_MASTER_KEY", "no source names RAILS_MASTER_KEY", "a duplicate RAILS_MASTER_KEY whose last line is empty", "an inline comment as the RAILS_MASTER_KEY value", "an empty double-quoted RAILS_MASTER_KEY with a comment", "an empty single-quoted RAILS_MASTER_KEY with a comment", "secrets with an empty RAILS_MASTER_KEY", "the empty-key message names the missing common source", "secrets with a commented RAILS_MASTER_KEY" |
| K5  | At deploy: no source file exists, `RAILS_MASTER_KEY` is not in the hook's environment, or the destination's source is missing | Fail.                                                                                                                                                                                          | `commands/hook.rb` (`env(secrets: true)`)      | "a deploy without a Kamal secrets source", "a deploy without RAILS_MASTER_KEY in the environment", "a deploy without its destination source"                                                                                                                                                                                                                                                                   |

`RAILS_MASTER_KEY` must not read a key file (SEC-07). Every assignment of the
key in every source and every example is classified, not only the last one,
because Dotenv runs the substitution of every line. Before rows M1–M9 apply,
each value is normalized in this order:

1. It is read with the Dotenv line grammar and its quote rules.
2. `$NAME` and `${NAME}` are replaced from earlier assignments in the same
   sources, as Dotenv does before it runs a command. A name that is not
   assigned there stays as written.
3. Inside `$(...)` and backticks, the text is split into simple commands at
   `;`, `&`, `|`, `&&`, `||`, newlines, and nested `$(` or backticks.
4. Each simple command is split into words as the shell does, keeping track
   of which parts of each word were quoted (`Shellwords.split` alone loses
   that).
5. Leading `VAR=value` words and an `env` wrapper with its options are
   removed. The string of `env -S` or `--split-string` is split again with
   `Shellwords`. The program is the basename of the first remaining word.
6. Brace expansion applies to the unquoted parts of a word only, as bash
   does it, before ANSI-C decoding: a comma list expands, nested lists
   included (`config/{master,{credentials/production,x}}.key` gives
   `config/master.key`, `config/credentials/production.key` and
   `config/x.key`), and so does a sequence (`ke{y..y}` gives `key`;
   `{1..3}` gives `1 2 3`; a leading `+` is accepted on numeric bounds and
   on a step, a step of 0 reads as 1, and a zero-padded numeric sequence
   pads every value to the widest original bound, sign included:
   `{01..03}`, `{-05..03}`, `{001..5..2}`). A group with neither stays
   literal (`config/{master.key}`), as does an inner group without a comma
   (`{master,{x}}` gives `master` and `{x}`). ANSI-C `$'…'` segments are
   quoted for brace expansion and decoded after it (escaped quotes do not
   close the segment; `\x`, `\u`, `\U`, octal and control escapes decode
   as the shell does; an invalid code point fails with a rule message).
   Quoted text stays as written (#2441, #2799, #2807–#2810).
7. A word, a `file://` or `@` reference, or a `<` target names a key file
   when its cleaned path (without `./`, `//` and `..`) is, or ends with,
   `config/master.key` or `config/credentials/production.key`, or matches one
   of them as a glob.

| #   | Input                                                                                                                                                                                                                                                                                                                         | Result                                                                                                     | Source                                                                       | Canary                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| --- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| M1  | The value is a key path, or a simple command whose program is not a listed manager names a key file (`cat`, `head`, `tr`, a `<` target, an interpreter, or `env -S 'cat …'`)                                                                                                                                                   | Fail.                                                                                                      | SEC-07                                                                       | "secrets reading config/master.key", "an exported RAILS_MASTER_KEY reading config/master.key", "a colon RAILS_MASTER_KEY reading config/master.key", "a quoted RAILS_MASTER_KEY reading config/master.key after #", "a RAILS_MASTER_KEY reading a production key", "a backslash-escaped key path", "a doubled-slash key path", "a glob over the key path"; new: `$(env -S'cat config/master.key' op read op://Vault/x)`, and its `--split-string=`, `-iS` and `-uX -S` spellings (#2374); `$(cat config/master{.key,})` (#2373); a key path held in an earlier assignment and read through `$NAME`; a nested brace list and a brace sequence that name a key path (#2441); new (#2799, #2807, #2808): "a brace sequence with step zero naming the key path", "a brace sequence with a plus step naming the key path", "a bash `\U` escape naming the key path", "a brace after an ANSI-C quote naming the key path", "a literal ANSI-C brace value passes", "zero-padded brace sequences match bash" |
| M2  | A listed manager's read that names a key path as its item reference: `op read`, `bw get`, `pass show`, `security find-generic-password`, `security find-internet-password`, `vault kv get`, `aws secretsmanager get-secret-value`, `gcloud secrets versions access`, `az keyvault secret show`, `doppler secrets get`, `infisical secrets get`. This includes any path to the program, `VAR=value` prefixes, and an `env` wrapper with any options, `-S` included | Pass. The reference names a store item, not the file (#1817), and every form the shell accepts is accepted. | SEC-07; owner decision 2026-12-12                                            | "a password-manager reference naming config/master.key", "a password-manager reference naming the production key", "a pass read of the key name", the per-manager loop (security, security internet, vault, aws, gcloud, az, doppler, infisical, absolute-path op, env-prefixed op, env wrapper op, env -i op, op force flag); new: `env -S 'op read op://…'` passes (#2374)                                                                                                                                                       |
| M3  | A listed manager told to read or write a local file through its own options: `op run`, `op inject`, `file://`, `@path`, `--file`, `--out-file`, `--data-file`, `-output`, `--f=`, `--cli-input-json` or `--cli-input-yaml` with `file://` or `@`, a manager output file                                                       | Fail.                                                                                                      | SEC-07 (#2336)                                                               | "a password-manager run that reads config/master.key", "a password-manager inject that reads config/master.key", "a manager reference with a file:// path", "a manager reference with an @file path", "a manager reference with a --file argument", "a quoted file:// path", "a single-quoted file:// path", "a quoted --file argument", "a quoted @file argument", "a quoted --cli-input-json file", "a manager output file", "a cli-input-yaml file", "a cli-input-yaml @file", "an abbreviated file option", "a vault output file"; new: `op read $'file://config/master.key'` (#2373) |
| M4  | A program outside the list that names a key path                                                                                                                                                                                                                                                                              | Fail (M1).                                                                                                 | SEC-07                                                                       | "a manager outside the documented list"                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| M5  | A manager read combined with a command that names a key file: `\|\|`, `;`, `&`, a pipe, `&&`, a nested substitution, a backtick                                                                                                                                                                                                 | Fail. The other command is classified by M1.                                                               | SEC-07                                                                       | "a password-manager fallback that reads config/master.key", "a password-manager sequence that reads config/master.key", "a password-manager pipe that reads config/master.key", "a password-manager chain that reads config/master.key", "a nested substitution that reads config/master.key", "a backtick after a password-manager reference"                                                                                                                                                                                                                   |
| M6  | A line that reads a key file, followed by a later line that is safe                                                                                                                                                                                                                                                           | Fail. Dotenv runs every line.                                                                              | Dotenv                                                                       | "a dangerous RAILS_MASTER_KEY overridden by a safe line"                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              |
| M7  | A comment that names a key path                                                                                                                                                                                                                                                                                               | Pass.                                                                                                      | Dotenv                                                                       | "a RAILS_MASTER_KEY whose comment names config/master.key"                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| M8  | An inline `--cli-input-json` value that is not a file reference                                                                                                                                                                                                                                                               | Pass.                                                                                                      | SEC-07                                                                       | "an inline cli-input-json manager read"; new: `--cli-input-json '{"SecretId":"config/master.key","VersionStage":"AWSCURRENT"}'` passes (quoted braces are not expanded)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| M9  | A brace group whose expansion would produce more than 1024 values                                                                                                                                                                                                                                                             | Fail with a rule message before generating the values.                                                     | SEC-07; OPS-06                                                               | "a brace range over the limit"                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |

Tracked files, examples, the build environment, the image and the credentials:

| #   | Input                                                                                                                                                                                                                                                                                                                                         | Result                                                                                                                                                                                                                                                                                                                          | Source                 | Canary                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| --- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| T1  | A tracked `.env*` file other than `.env.ci.production`; `config/master.key*`; `config/credentials/*.key*` other than the dummy key; `.kamal/secrets*` other than `.kamal/secrets.example`; any tracked path under a resolved `secrets_path` other than `<secrets_path>.example`. Backups count, as do `./`, `..` and symlinked-root spellings, and a file deleted from the worktree that is still tracked | Fail, listing the paths.                                                                                                                                                                                                                                                                                                        | SEC-07                 | "tracked .env.local", "tracked production key", "tracked .kamal/secrets-common", "tracked .kamal/secrets.bak", "a tracked .kamal/secrets deleted from the worktree", "tracked .kamal/secrets_old", "tracked config/master.key.bak", "tracked production key backup", "tracked production key with an underscore suffix", "tracked production key with a dash suffix", "tracked production keys file", "tracked .kamal/secrets", "a tracked custom secrets file under ./", "a tracked custom secrets file under ..", "a tracked custom secret behind a symlinked root", "a tracked custom secrets backup with an _old suffix", "a tracked backup beside a .kamal/secrets custom example", "a tracked custom destination secrets file", "a tracked custom secrets backup", "a tracked custom base secrets file with a destination" |
| T2  | An untracked source, or a tracked example                                                                                                                                                                                                                                                                                                   | Pass.                                                                                                                                                                                                                                                                                                                           | SEC-07                 | "present but untracked .kamal/secrets with a tracked example", "an untracked .kamal/secrets-common with the key", "a tracked custom secrets example", "a tracked example under a .kamal/secrets custom path"                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| E1  | The examples: `.kamal/secrets.example` with the default path; `<secrets_path>.example` when present; the default example beside a custom path when it exists                                                                                                                                                                                | Each example's last `RAILS_MASTER_KEY` must have a non-empty value once quotes are removed. The check is lenient, because Kamal never reads the example: a bare `export` of another key, spaces around `=`, and a colon are allowed. M1–M9 apply to examples too. The default example is required with the default path, and when a source is untracked beside it. | OPS-06                 | "secrets without RAILS_MASTER_KEY", "secrets example with a commented RAILS_MASTER_KEY", "secrets example with a RAILS_MASTER_KEY substring", "secrets example with an empty RAILS_MASTER_KEY", "secrets example with a whitespace-only RAILS_MASTER_KEY", "a secrets example with export", "a secrets example with spaces around =", "a secrets example with a colon", "an example with a bare export of another key", "an example with only a bare RAILS_MASTER_KEY export", "a custom secrets example without RAILS_MASTER_KEY", "the default example is checked beside a custom one", "a missing default secrets example beside an untracked source" |
| V1 | `.env.ci.production`, read with the Dotenv grammar and substitutions disabled | Comments, blank lines, `export`, single quotes and plain values pass. A missing file fails. | OPS-06 | "comments, a blank line and export in .env.ci.production", "a quoted value in .env.ci.production"; new: a missing file |
| V2 | A line or value that the shell and Dotenv read differently. The `Dockerfile` runs `set -a && . ./.env.ci.production` in the image's POSIX shell (dash in the Debian base image) | One rule (#2398), written as an allow-list because a deny-list leaks. A differential test of dash 0.5.12 against `EnvFile` on dotenv 3.2.0 found these lines read differently: `KEY=a#b`, `KEY=a"b"`, `KEY=~/x`, `KEY=a:~/x`, `KEY='a\'b'`, `KEY="a\b"`, `KEY="x"#c`, `KEY: yaml`, `KEY=a b`, `KEY=a>b`, and CRLF. Every line that is not blank and not a comment is `KEY=value` or `export KEY=value`, with optional leading whitespace and a key matching `[A-Za-z_][A-Za-z0-9_]*`. The value is one of: empty; unquoted, using only `A-Z a-z 0-9 _ . / : @ % + , = -`; single-quoted with no `'` or `\` inside; or double-quoted with no `"`, `$`, backtick or `\` inside. After the value comes the end of the line, or whitespace and then a `#` comment. CRLF line endings fail, because the shell keeps the CR in the value. Anything else fails, giving the line number and never the line text. | OPS-06; `Dockerfile` | "a malformed .env.ci.production line", "spaces around = in .env.ci.production", "a bare key in .env.ci.production", "a space after = in .env.ci.production", "a UTF-8 BOM in .env.ci.production", "a CRLF .env.ci.production" (flips to fail); new, one per class (#2398): `KEY= # note` and `KEY=abc # note` pass; `KEY=a#b`, `KEY=a"b"`, `KEY=~/x`, `KEY='a\'b'`, `KEY="a\b"`, `KEY="x"#c`, `KEY: yaml`, an unquoted space, `$(id)`, a backtick, `;` and `>` fail |
| U1 | The image Kamal builds for each checked profile and merged view: the file its `builder.dockerfile` names (default `Dockerfile`, read from the repository root as Kamal reads it), at the stage its `builder.target` names (default the last stage), with each `builder.args` value replacing the default of the `ARG` it names, as `--build-arg` does (#2462). That stage's effective `USER` as Docker resolves it: instructions are case-insensitive; parser directives follow U1e, continuations follow U1a, heredoc bodies follow U1b–U1d, and `ONBUILD` triggers follow U1f; the stage's last `USER`, else its parent stage's (recursively); stage and global `ARG` (a global `ARG` is visible only after the stage declares it again, and stage `ARG` defaults expand from the stage's current `ARG` and `ENV` values) and multi-variable, legacy or inherited `ENV` values substituted (`$VAR`, `${VAR}`, `${VAR:-default}`, where the default applies when the value is unset or empty); a stage inherits its parent's `ENV` and `USER` but not its `ARG`s; an `ENV` takes precedence over an `ARG` of the same name, whether the stage set it or inherited it; any other substitution form (`${VAR:+word}`, `${VAR-word}`, `${VAR+word}`, `${VAR#word}`, `${VAR%word}`, `${VAR/old/new}`) is left unresolved. A `FROM` skips its options (`--platform=…`) and names an earlier stage by that stage's `AS` name in any letter case; any other name is an image, a number included (Docker 29.1.3 pulls `FROM 0` as an image; it is not stage 0) | It fails when the user is missing, `root`, numerically 0 (a signed zero included), has an empty user id, contains whitespace, or is unresolved, and when there is no `Dockerfile`. It also fails, naming the profile or view and the key, when `builder.dockerfile` names a missing file, `builder.target` names no stage of that file, or `builder.pack` is set (a buildpack image has no Dockerfile to resolve) (#2462). | SEC-07; Kamal 2.12 `configuration/builder.rb` (`dockerfile`, `target`, `args`, `pack`) | "final stage without USER", "USER root after a non-root user", "USER 00", "ARG UID=0", "a final stage that inherits its parent's non-root user", "a USER from ENV", "a USER from a global ARG", "an inherited root user", "an unresolved USER", "a multi-variable ENV that resolves to root", "a multi-variable ENV non-root user:group", "a child stage inherits its parent's ENV", "a child stage inherits a root ENV", "a lowercase final from is root", "lowercase instructions are read", "a lowercase user root after a non-root user", "an empty ARG uses the :- default", "a legacy ENV value is read", "a comment inside a USER continuation is root", "a comment inside a USER continuation is skipped", "an ARG default expands an earlier ARG", "an ARG default expands an ENV", "lowercase from, as, env and user are read", "a global ARG without a stage redeclaration is root", "an empty user id with a gid is root", "a signed zero user id is root", "a continued USER value is read", "a USER with whitespace fails closed"; new: no `Dockerfile`; new (#2462): `builder.target` naming a non-root stage before a root last stage passes, `builder.target` naming a root stage before a non-root last stage fails, `builder.args` that set the `USER` `ARG` to 0 fail, `builder.dockerfile` naming a USER-less file fails, a missing `builder.dockerfile`, an unknown `builder.target` and `builder.pack` each fail, and a destination overlay that sets one of these keys is checked on its merged view; new (#2463): a `COPY` heredoc line `user nginx;` in a USER-less final stage fails, and a heredoc line `USER root` in a non-root stage passes; new (#2511): a quoted `<<` in a `RUN` argument does not start a heredoc (the later `USER root` fails), a heredoc opened on a continued `RUN` line is skipped, and a `<< WORD` with a space is skipped; new (#2527): a comment line, an empty continuation line, and a trailing space after a continuation backslash before a heredoc each fail a USER-less stage, and the comment shape with a later `USER 1000:1000` passes; new (#2631): `FROM --platform=linux/amd64 base` inherits `base`'s non-root user (passes); `FROM BASE` names a stage declared `AS Base` (passes); `FROM 0` after a non-root stage 0 is an image, so a final stage without its own `USER` fails as missing; `ENV UID=0`, then `ARG UID=1000` and `USER $UID`, fails; an inherited `ENV UID=0` beats the stage's `ARG UID=1000` (fails); `USER ${UID:+0}`, `${UID-0}`, `${UID+0}`, `${UID#1000}0`, `${UID%1000}0` and `${UID/1000/0}`, which Docker resolves to 0, each fail as unresolved |
| U1a | A continued instruction: a `\` at the end of a line, with optional spaces or tabs after it, joins the next line; a line ending in `\\` does not continue; comment lines and empty lines between the joined parts are removed first (BuildKit's `lineContinuationRegex` `([^\\])\\[ \t]*$` or `^\\[ \t]*$`, and `Parse`'s comment and empty-line skip) (#2527, #2529). Every later decision is made on the joined line: its first word is the instruction's keyword (for `ONBUILD`, the next word is the trigger's keyword), whatever physical line a word started on (#2620). `\` is the only continuation character U1 models; U1e refuses a file that sets another | The joined line is one instruction; a removed line is not. A `USER` after a line that did not continue is an instruction. A keyword split by a continuation is that keyword (`RU\` + `N <<EOF` is a `RUN`, `US\` + `ER root` is a `USER`); a physical line that starts with `RUN` or `USER` inside another instruction's continuation is part of that instruction (`CMD echo \` + `RUN <<EOF` is a `CMD` and opens no heredoc). | OPS-06; BuildKit `frontend/dockerfile/parser/parser.go` (`trimContinuationCharacter`; `Parse` builds the node from the joined line before it looks for heredocs) in Docker 29.1.3 (the version the gate probes; BuildKit v0.26.2) | "a comment inside a USER continuation is root", "a comment inside a USER continuation is skipped", "a continued USER value is read", "a comment line inside a continued RUN before a heredoc", "an empty continuation line before a heredoc", "a trailing space after a continuation backslash before a heredoc", "a comment line inside a continued RUN before a heredoc, with a later USER", "a doubled backslash does not continue the line"; new (#2620): a `RUN` keyword split by a continuation opens its heredoc (`RU\` + `N <<EOF` with the body line `USER 1000` in a USER-less stage fails), a `CMD` continued onto a physical line `RUN <<'LABEL x=y'` opens no heredoc (the later `USER root` fails), and a `USER` keyword split by a continuation is read (`USER 1000`, then `US\` + `ER root`, fails) |
| U1b | A heredoc on a RUN/COPY/ADD instruction (including `ONBUILD RUN`, `ONBUILD COPY` and `ONBUILD ADD`), decided on the joined line of U1a: the instruction can hold heredocs only when its keyword (for `ONBUILD`, the trigger's keyword) is `RUN`, `COPY` or `ADD` and it is not in JSON (exec) form; a heredoc opens only where a shell word starts with optional digits and `<<` or `<<-`; the bodies start on the physical line after the instruction's last line and are read in order, one per heredoc word (`RUN <<A <<B`); each body ends at the first line equal to its delimiter word once the line ending (`\n` or `\r\n`) is removed, with leading tabs stripped for `<<-`; a body line never continues. BuildKit lexes the instruction into words and applies `^(\d*)<<(-?)\s*([^<]*)$` to each word (`Node.canContainHeredoc`, `heredocsFromLine`, `ParseHeredoc`; `shell.Lex.processPossibleHeredoc`) (#2463, #2511, #2528, #2611, #2620) | The bodies are not instructions; a later `USER` after the last terminator is. A JSON-form instruction (`RUN ["…"]`) opens no heredoc, whatever its strings hold. | OPS-06; BuildKit `frontend/dockerfile/parser/parser.go` (`Parse`, `canContainHeredoc`, `trimNewline`), `frontend/dockerfile/shell/lex.go` in Docker 29.1.3 (the version the gate probes) | "a COPY heredoc line user nginx; in a USER-less final stage", "a heredoc line USER root in a non-root stage", "a <<- heredoc with an indented terminator is not an instruction", "a heredoc opened on a continued RUN line is not an instruction", "a variable delimiter keeps its text and its body is skipped", "a file-descriptor heredoc is a heredoc", "an arithmetic command with << is a heredoc", "an ONBUILD RUN heredoc body is not an instruction", "an ONBUILD RUN heredoc line USER root in a non-root stage", "an ONBUILD COPY heredoc line USER root in a non-root stage", "an ONBUILD ADD heredoc line USER root in a non-root stage"; new (#2620): a JSON-form `RUN ["true", "<<LABEL x=y"   ]` opens no heredoc (the later `USER root` fails), two heredocs on one `RUN` are both bodies (`RUN <<A <<B` whose second body is `USER root`, in a non-root stage, passes), a body line ending in `\` does not continue into its terminator (the later `USER root` fails), and a terminator line ending in `\r\n` ends its heredoc (the later `USER root` fails) |
| U1c | The heredoc word after `<<`: `<<` may be followed by spaces or tabs, `<<-` may not (`<<- EOF` has no word and is not a heredoc); the word is one shell word with its quotes removed (`<<'one two'` gives `one two`, `<<eo'f'` gives `eof`), an unset `$EOF`, `${EOF}` or `$1` stays literal, a `\` escapes the next character outside quotes, inside double quotes it escapes only `"`, `$`, `\` and a newline (before any other character it stays literal, and single quotes are literal), and `<` cannot appear in the word. A word the scanner cannot model (an unbalanced quote, ANSI-C quoting, a backtick, `<`) makes U1 refuse with a message naming the instruction rather than reading its body as instructions (#2528, #2546, #2611). These two characters are judged on the raw word, in every quote mode: a `<` or a backtick anywhere in it makes U1 refuse, whether it is bare, escaped with `\`, or inside single or double quotes (#2653). For `<` this follows BuildKit: the word does not match `[^<]*`, so the instruction opens no heredoc and Docker reads the lines after it as instructions (#2653's probe: Docker 29.1.3 fails `RUN cat <<'a<b'` with `unknown instruction: a<b`). For a backtick inside quotes or escaped, refusing is a superset of BuildKit's reading, which accepts it, kept simple on purpose | The body ends at that delimiter; when the scanner cannot model the word, it refuses rather than passes. | OPS-06; BuildKit `heredocFromMatch` and the `shell` quote rules (`processDoubleQuote`) in Docker 29.1.3 (the version the gate probes) | "a quoted delimiter with a space ends at its terminator", "a mixed-quoted delimiter ends at its unquoted terminator", "an escaped quote before << does not hide the heredoc", "a space after <<- is not a heredoc", "a numeric file-descriptor heredoc ends at its word", "a << WORD with a space is not an instruction", "an ANSI-C quoted delimiter is refused", "a backtick delimiter is refused", "a double-quoted unescapable backslash ends at its delimiter", "a double-quoted unescapable backslash with a non-root final user passes", "a double-quoted backslash before a dollar is unescaped", "a double-quoted backslash before a backslash is unescaped", "a double-quoted escaped quote is unescaped"; new (#2653): in a non-root stage, each of `RUN cat <<'a<b'`, `RUN cat <<"a<b"`, `RUN cat <<a\<b`, ``RUN cat <<'a`b'`` and ``RUN cat <<"a`b"``, followed by `USER root` and a line holding the word, is refused |
| U1d | A `<<` that does not begin a shell word (`x=1<<2`, `$((1<<2))`, `"1"<<EOF`), a here-string `<<<`, and an empty delimiter (`<<`, `<<""`) | Not a heredoc: the following lines are read as instructions. | OPS-06; BuildKit's word regexp and `<<<` handling in Docker 29.1.3; protocol section 5 threat model (crafted input fails closed) | "an assignment word with << is not a heredoc", "a << in arithmetic is not a heredoc", "a later USER root after << arithmetic is read", "a quoted << in a RUN argument does not start a heredoc", "a <<< here-string is not a heredoc", "a later USER root after a here-string is read" |
| U1e | Parser directives (#2621). BuildKit reads them before the first instruction: it removes a UTF-8 byte-order mark from the first line and leading whitespace from each line; a line matching `^#\s*([a-zA-Z][a-zA-Z0-9]*)\s*=\s*(.+?)\s*$` whose key is `syntax`, `escape` or `check`, in any letter case, is a directive, and the first line that is not one ends them (an empty line, a plain comment, an instruction). An `escape` directive sets the escape and continuation character to `\` (the default) or `` ` `` | U1 models only `\`. The file fails, naming the directive's line, when any line before its first instruction, with a byte-order mark and leading whitespace removed, matches that pattern with the key `escape` (any letter case) and a value other than `\`. This is a superset of BuildKit's reading, kept simple on purpose: it also refuses such a line after an empty line or a plain comment, which BuildKit reads as a comment. `# escape=\` changes nothing. The result does not depend on the builder. | OPS-06; BuildKit `frontend/dockerfile/parser/directives.go` (`DirectiveParser.ParseLine`) and `parser.go` (`Parse`, `discardBOM`, `setEscapeToken`) at v0.26.2 (Docker 29.1.3); protocol section 5 (crafted input fails closed) | new (#2621): a backtick `escape` directive after the template's `syntax` and `check` directives fails, both where it would hide a later `USER 1000` (`USER root`, then ``RUN echo ` `` + `USER 1000`) and where U1 would otherwise join a `\` line (`USER 1000`, `RUN echo \`, `USER root`); a spaced, upper-case directive after leading whitespace (``  #  ESCAPE = ` ``) fails; a backtick directive after a byte-order mark fails; a backtick directive after an empty line fails (the superset); `# escape=\` with `USER 1000` passes |
| U1f | An `ONBUILD` instruction whose trigger is `USER`, `ENV` or `ARG`, in any letter case and after U1a joining, in any stage of the file (#2622). A trigger runs when a later build starts `FROM` the image that holds it, before that stage's own instructions, and an `ENV` it sets takes precedence over an `ARG` of the same name | The file fails, naming the instruction's line and its stage. U1 does not model triggers, so it refuses them wherever they are, including in the target stage and in a stage the target does not inherit from. Whether a builder runs an in-file stage's triggers for a later `FROM <stage>` does not change the result. Only instructions are refused: a line inside a heredoc body (U1b), such as `ONBUILD USER root` in a `RUN <<EOF` body, is not an instruction and is not refused. Other triggers (`ONBUILD RUN`, `COPY`, `ADD`, `WORKDIR`, …) are not refused; their heredocs follow U1b, and the existing canaries for an `ONBUILD RUN`, `COPY` or `ADD` heredoc keep their results. | OPS-06; Dockerfile reference (`ONBUILD`; `ENV` takes precedence over `ARG`); Docker 29.1.3's classic builder runs an in-file stage's triggers (probed; BuildKit not run); protocol section 5 (crafted input fails closed) | new (#2622): `ONBUILD USER root` in the parent stage of a USER-less final stage fails; a lower-case, continued `onbuild \` + `user root` fails; `ONBUILD ENV UID=0` in the parent stage, with `ARG UID=1000` and `USER $UID` in the final stage, fails; `ONBUILD USER root` in a non-root final stage fails (the superset); an `ONBUILD RUN true` in the parent stage of a non-root final stage passes; a `RUN <<EOF` body line `ONBUILD USER root` in a non-root stage passes |
| W1  | The daily advisory workflow                                                                                                                                                                                                                                                                                                                 | It fails when the workflow is missing or not scheduled. The template repository uses the payload audits workflow.                                                                                                                                                                                                                                                  | SEC-07                 | "missing daily advisory workflow", "template repository uses the payload audits workflow"                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| C1  | Production credentials without `--deploy` | The paths are compared when a production key is available (`RAILS_MASTER_KEY`, or `config/credentials/production.key`), and the comparison is skipped when none is. An empty production file is the template state: it is skipped and the run says so. | BE-08 | "empty production credentials outside a deploy", "an extra production credential path", "a different extra production credential path" |
| C2  | At deploy, with the key from the hook's environment only: an empty production file, a missing key path, a blank value, a reused dummy value, the dummy key | Fail, printing paths and never values. | BE-08 | "empty production credentials at deploy", "partial production credentials at deploy", "the committed dummy key at deploy", "the committed dummy values with a fresh key", "a blank production credential" |
| C3  | A production key is available but `config/credentials/production.yml.enc` is missing; the dummy credentials are missing; the credentials cannot be read                                                                                                                                                                                  | Fail.                                                                                                                                                                                                                                                                                                                           | BE-08                  | new                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| C4  | Complete production credentials that are not the dummy ones, at deploy                                                                                                                                                                                                                                                                        | Pass.                                                                                                                                                                                                                                                                                                                           | BE-08                  | "complete non-dummy production credentials at deploy"                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |

Boundary rows. The guard does not detect these, by design:

| #   | Input                                                                                                                                                                                                                                                                       | Result                                                                                                                                                                                                                                                                                | Source                                                                    | Canary |
| --- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------- | ------ |
| B1  | A config file outside `config/deploy*.yml`, selected with `-c`                                                                                                                                                                                                              | Not discovered: `bin/ci` cannot see it, and the hook gets no config path. Under a destination, F10 fails the deploy; without one, the hook does not check it. A direct `script/ci/deploy_preflight -c FILE` run checks it as R4 says, P7's raw scan included (#2443). Keep deploy profiles under `config/`.                                                                                                     | `tags.rb` (hooks get no config path)                                      | none   |
| B2  | A key-file name that exists only at run time: built by a command, taken from a variable set outside the sources, read from another file, through `eval`, variable indirection, an encoding, or a local script, alias or function named like a manager (a script called `op` in the app) | Not detected. The guard never runs the value (R6), so it cannot see a name built at run time. Under the threat model of implementation protocol section 5, this is input crafted to slip past a CI guard: S3 at most. A finding in this class is closed as not planned and cites this row; it gets no per-shape fix. | protocol section 5 (threat model); owner decision 2026-12-12              | none   |
| B3  | A Kamal version after 2.12.0                                                                                                                                                                                                                                                | The table is pinned to Kamal 2.12.0. The pull request that upgrades Kamal re-reads every Kamal source in this table and updates the rows first.                                                                                                                                       | WF-06                                                                     | none   |
| B4 | The configuration of an image that a `FROM` pulls (not a stage of the file): its `USER`, its `ENV`, and its `ONBUILD` triggers | Not read. A stage gets its user from the file: a chain that sets no `USER` fails as missing (U1). An `ENV` that the base image or its triggers set takes precedence over an in-file `ARG` of the same name, so `ARG UID=1000` and `USER $UID` over a base image with `ENV UID=0` resolve to 1000 in U1 and to 0 in Docker. A base image chosen so that this happens is input crafted to slip past a CI guard: S3 at most under implementation protocol section 5. | protocol section 5 (threat model); Dockerfile reference (`ENV`, `ARG`, `ONBUILD`) | none |
| B5 | A Dockerfile parser other than BuildKit v0.26.2's: a `syntax` directive or a `BUILDKIT_SYNTAX` build argument that names another frontend, or a later `docker/dockerfile:1` release (the template's `# syntax=docker/dockerfile:1` line makes a BuildKit build fetch the current 1.x frontend) | The U rows are pinned to BuildKit v0.26.2 as Docker 29.1.3 vendors it, the version the gate probes. Another frontend is not modelled. A finding that shows a newer `docker/dockerfile:1` parsing a shape differently is a missing or wrong U row: fix the table first. The pull request that moves the pinned Docker version re-reads every BuildKit source in this table and updates the rows first. | WF-06; Dockerfile reference (parser directives: `syntax`; built-in build argument `BUILDKIT_SYNTAX`) | none |

### OPS-07 — Backups and retention (MUST · ADR-10, ADR-33)

| Data | Value | Policy |
| --- | --- | --- |
| Audit records | must survive | in the PostgreSQL backups; kept for a configured period (for example 365 days), then removed by dropping whole monthly partitions (OPS-08) |
| Sessions | losing them only forces sign-in | in the backups, but never restored: every restore empties `core_sessions` before the app takes traffic (below); purged in batches after expiry (SEC-08) |
| Idempotency keys | short-lived | purged in batches once older than their retention, which is at least the absolute session lifetime (SEC-08) plus a margin, for example 24 hours against 12-hour sessions; a form token older than the retention is refused (BE-15) |
| Queue, cache, cable | transient | in the backups because they share the primary database; jobs restored from a backup may run again, which BE-11 makes safe |
| Export files | short-lived | in Active Storage, not backed up; expire after a few hours and are purged with their records (BE-18) |

- Back up PostgreSQL with point-in-time recovery: continuous WAL archiving
  plus regular base backups, stored off the host. A managed service provides
  this; for the Kamal accessory, pgBackRest does (ADR-33). Never copy the data
  directory of a running database.
- Run a restore drill on a schedule: restore to a chosen point in time into a
  scratch environment, and write down the recovery point and recovery time you
  actually achieved.
- Every restore, drills included, empties `core_sessions` (the migration role,
  which owns it, truncates it) before the app takes traffic. A point-in-time
  restore brings back every session revoked after the recovery point
  (sign-out, sign-out everywhere, a refresh `401`), and its cookie would work
  again until absolute expiry. Everyone signs in again, which SEC-16 already
  accepts. Idempotency keys claimed after the recovery point are lost the same
  way, so a resubmitted form may write again (BE-15). The drill asserts the
  table is empty after its restore.
- Purges run in batches and audit retention drops partitions, so retention
  never becomes one long delete that holds locks or leaves the table full of
  dead tuples. On an S3-compatible service, a bucket lifecycle rule MAY act as
  a backstop for export expiry.

### OPS-08 — Audit the events that matter (MUST · ADR-09)

Append-only audit records for:

- sign-in success and failure, sign-out, sign-out everywhere, and sessions
  revoked because refresh returned `401` or the resent call got a second
  `401` (SEC-04);
- authorization denials (`403`), with the policy and page;
- rate-limit hits on authentication endpoints;
- downloads and exports;
- every write action: resource, action, outcome, and the upstream id.

Each record stores the time, viewer id, request id, trace id, a truncated IP
address, the user-agent family, the event, the outcome, and the target. Never
store passwords, tokens, or request bodies. The user-agent family is one of
a fixed set (for example `chrome`, `edge`, `firefox`, `safari`, `other`),
mapped by one core helper; the raw header is never stored, and the helper's
spec maps an unknown, empty, and oversized header to `other`.

- **One recorder, every outcome.** Core records a write's audit row in two
  places only: the write path, for the outcomes it handles (success, `422`,
  conflict, a refused claim, BE-13, BE-15), and the error responder, with
  outcome `failure`, for a non-GET request that raises. Never only in an
  `after_action`, which does not run when the action raises or a callback
  halts (BE-24). A request-scoped marker makes it exactly one row per
  audited request: a write refused with `403` records the denial, not a
  second row. Core's session-less endpoints (BE-02) record none, and a read
  that fails records no write row. A core request spec drives each outcome
  (success, `422`, conflict, `403`, an upstream `503`, a raise in a
  callback) and asserts exactly one row, or none for the session-less
  endpoints and for a `GET` that fails with an upstream `503`.

One core helper truncates the IP address: it parses the value with `IPAddr`,
applies `native` first (an IPv4-mapped address such as `::ffff:203.0.113.77`
would otherwise truncate to `::`, and every such client would look the same),
then keeps the /24 of an IPv4 address or the /48 of an IPv6 address, and
stores `nil` for a value that does not parse. Its spec covers all three forms.

- **Append-only by the database.** A trigger rejects every `UPDATE` and
  `DELETE` on audit rows, whatever code or console issues them, and a spec
  proves both are refused. The trigger is defined on the partitioned table so
  every partition carries it (verify on the pinned PostgreSQL version).
- **Two database roles.** A migration role owns the tables and runs
  migrations, the entrypoint's boot-time `db:prepare` included (BE-22: an
  environment switch that `config/database.yml` reads, set for that one
  command). The runtime role, which Puma, Solid Queue, and consoles use,
  owns no table: it reads and writes the other tables as usual, but on the
  audit tables it has only `INSERT` and `SELECT`, with no `UPDATE`, `DELETE`,
  or `TRUNCATE` (row triggers do not fire on `TRUNCATE`). Without ownership it
  cannot disable the trigger either. `config/database.yml` defines both roles,
  and the BE-21 spec reads both. `script/ops/database_roles.sql` creates both
  roles: a superuser runs it once per database before the first `db:prepare`,
  with the passwords as `psql` variables. It is re-runnable, and on an
  existing database it transfers ownership of the existing tables and
  sequences to the migration role, so the release that introduces the roles
  runs it before its first deploy. It also clears an existing role's elevated
  attributes and every role membership (a predefined role such as
  `pg_read_all_data` or `pg_execute_server_program` would defeat the
  ownership boundary), removes `CREATE` on schema `public` from `PUBLIC` and
  from the runtime role, and fails with the named attribute or membership when
  only a superuser can clear it. A database still owned by the runtime role
  is moved to the migration role (the owner is an implicit member of
  `pg_database_owner` and can drop it). A real-database spec runs it twice on
  a scratch database and checks ownership, every privilege, the attribute
  reset, the membership revoke, and the database-owner move.
- **Partitioned by month.** The audit table, `core_audit_events`, lives in
  `engines/core/db/migrate` with the other kernel tables (ARCH-03) and is
  partitioned by month on the event time. One idempotent routine creates the
  upcoming monthly partitions and a DEFAULT partition. It runs on boot in
  development and test, and from a scheduled job in production. Creating and
  dropping partitions needs the owner, so the routine connects with the
  migration role (verify the multi-database setup that gives it that
  connection on the pinned Rails).
- **DEFAULT partition as a backstop.** If a month's partition is missing, rows
  land in the DEFAULT partition instead of failing the insert, and an alert
  fires as soon as it holds a row. PostgreSQL refuses to create a partition
  while the DEFAULT partition holds rows that belong in it, so the alert's
  runbook moves them without a row `DELETE`: detach the DEFAULT partition,
  create the missing month, copy the rows into the parent table, drop the
  detached table, and let the routine create a new DEFAULT partition (verify
  on the pinned PostgreSQL version).
- Retention drops whole partitions older than the retention period (OPS-07);
  dropping a partition is not a row `DELETE`, so retention needs no exception
  to the trigger.
- **What this does not stop.** The trigger and the roles stop the
  application, its jobs, and consoles on the runtime role. Anyone holding the
  migration role's or a superuser's credentials can still disable the trigger
  or drop a partition, and the migration credentials reach the container that
  migrates on boot (BE-22) and the partition routine. Audit records that must
  hold against that threat are also shipped to an external append-only store,
  which is an adopter's decision.
- Triggers and partitioning cannot be expressed in `schema.rb`, so the schema
  is kept as `structure.sql` (`config.active_record.schema_format = :sql`).
  The dump leaves out the audit partitions through the structure dump flags
  (`--exclude-table=core_audit_events_*`, which matches the partitions but not
  the parent table; verify the flag and the pattern on the pinned Rails and
  PostgreSQL), so a new month never changes the file; the routine above
  creates the partitions in every database. Product modules rarely own tables
  (ARCH-03), so `structure.sql` churn stays low.

### OPS-09 — Development runs in a Dev Container (MUST · ADR-28)

- The host needs only Docker (Docker Desktop, OrbStack, or similar) and an
  editor that supports Dev Containers. Nothing requires a cloud service.
- The definition in `.devcontainer/` starts from the Dev Container that Rails
  generates (`--devcontainer`) and adds Node, the Playwright browsers, and
  PostgreSQL as a service. The PostgreSQL image is pinned by version and
  digest, at the same major version as production (OPS-06).
- **Versions.** Ruby is pinned by the Dev Container image tag (and digest).
  Node and npm are pinned by `mise.toml` and installed inside the container
  from it. `mise.toml` names the Ruby version too, and so does
  `.ruby-version`, which the Gemfile reads (`ruby file:`); the production
  `Dockerfile` pins the same version in `ARG RUBY_VERSION`, because it cannot
  read `.ruby-version` (`ruby-` prefix). `script/ci/pins` fails unless
  `mise.toml`'s Ruby, `.ruby-version`, the `Dockerfile`, and the image tag
  agree, and unless every Node and npm pin agrees (`00_README.md`).
- **One prebuilt image.** A workflow that runs on changes to
  `.devcontainer/**` and to the root files the image's Dockerfile copies
  (`.ruby-version`, `mise.toml`, `package.json`, and `package-lock.json`, which
  fixes the Playwright browsers)
  builds the image and pushes it to the registry by digest,
  and the digest is recorded in `.devcontainer/image_digest`, committed
  through a pull request like any other change, never pushed to `main` by a
  workflow. A change to that file alone does not trigger a rebuild: the
  workflow's filter is `paths: [".devcontainer/**", "!.devcontainer/image_digest",
  ".ruby-version", "mise.toml", "package.json", "package-lock.json"]`
  (GitHub Actions refuses `paths` and `paths-ignore` on the same event). That
  file is the only place CI learns the digest: a first `ci.yml` job reads it
  and outputs the image reference, and every other `ci.yml` job, except one
  that needs Docker on the runner (OPS-06), runs in
  `container: ${{ needs.image.outputs.ref }}` (WF-03), so workflow YAML never
  contains the digest. `devcontainer.json` references the same image, and
  `script/ci/pins` fails unless its digest equals the file's. Passing locally
  and passing in CI therefore mean the same thing, and no CI job rebuilds the
  container. The digest file is a global input of `script/ci/affected`
  (`09_enforcement.md`).
- Windows: Docker Desktop on WSL2. Keep the repository in the WSL2 filesystem
  or in a container volume, not on `C:\`, where file watching and disk access
  through the mount are slow. `.gitattributes` forces `eol=lf`, so scripts and
  generated files are identical on every host.
- Vite listens on `0.0.0.0` inside the container, so the forwarded port
  reaches it (vite_ruby's `host` setting; verify the option when adopting).
  Ports 3000 (Rails) and 3036 (Vite) are forwarded.
- The production image is built from a separate `Dockerfile` (OPS-06); the
  Dev Container never ships.
