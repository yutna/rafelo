# Lessons learned

This file records what surprised the implementer, the root cause, the change
made, and any feedback on the specification. It cites rule IDs; it never
defines a rule.

## 2026-11-12 — v0.3.0 — issue #14

**What happened.** The gist's `AGENTS.md` was imported verbatim, but promoting
it to the root guide immediately would have instructed agents to run
`bin/check`, `bin/kernel_update`, the `rafelo:*` generators and npm scripts
that do not exist yet.

**Root cause.** `14_working_with_ai.md` describes the finished template, while
the conversion starts from a stock Rails baseline. A guide for the finished
state is not safe as an always-on guide during the build.

**What changed.** The gist guide remains the read-only copy at
`docs/architecture/AGENTS.md`. The root `AGENTS.md` is a truthful build-phase
guide that points at the spec and records which commands are still planned. It
is finalised in `v0.20.0` and audited against `14_working_with_ai.md` in
`v0.22.0`.

**Spec feedback.** `14_working_with_ai.md` and `AGENTS.md` describe the shipped
root guide as if the template already exists. Proposed wording: "During
template development, the root guide may be a staged guide; the shipped guide
must be finalised before GEN-07 lands." Related IDs: CT-09, WF-01, WF-02.

## 2026-11-12 — v0.3.0 — issue #14

**What happened.** The specification's topic files cite paths under
`engines/core/`, `engines/design_system/`, `script/ci/`, `bin/` and `.github/`
that the build has not created yet. A full `docs:check` path audit cannot be
green on the imported copies today.

**Root cause.** CT-09 applies a finished-repository path check to topic files
that are also the plan for building the finished repository.

**What changed.** The full `docs:check` path audit is scheduled for `v0.20.0`,
after the kernel, generators and application template paths exist. The spec
copies are never edited to satisfy the check. ID and ADR validation is applied
to AI files as they land.

**Spec feedback.** CT-09 should say whether the template's own pre-release
repository may stage docs path checks until the referenced kernel paths exist.
Related IDs: CT-09, GEN-07.

## 2026-11-12 — v0.3.0 — issue #14

**What happened.** The specification does not name a repository path for the
application template's payload tree.

**Root cause.** GEN-07 describes what `rails new -m` writes into an adopted
app, but the template repository also needs a source directory to copy and
render without mixing payload with its own `.github/` workflows.

**What changed.** The template will use `template/` as the payload source.
The repository's own `.github/` keeps its oss-kit callers and required checks.

**Spec feedback.** GEN-07 could name the recommended payload directory and
state that the template repository's own `.github/` is not the payload.
Related ID: GEN-07.

## 2026-11-12 — v0.3.0 — issue #15

**What happened.** The round 1 gate audit found two S2 findings: the published
provenance recipe counted the maintainer lessons file as a specification file,
and the implementation issue form did not require Evidence.

**Root cause.** The verification recipe used a directory glob after a
non-spec file joined the directory, and the form made four of five required
fields required. Neither finding touched the spec copies.

**What changed.** The recipe now names and excludes `lessons-learned.md`; the
Evidence field is required. Round 2 passed with only the two intended files in
the diff. The root guide's final rule-ID table and no-version-number cleanup
remain a non-blocking S3 item for `v0.20.0`/`v0.22.0`, tracked in Backlog.

**Spec feedback.** CT-09 verification recipes should say which files are
specification copies. WF-01 should say Evidence is required when an issue
claims rule IDs. Related IDs: CT-09, WF-01.

## 2026-11-12 — v0.4.0 — issue #32

**What happened.** The gate audit applied WF-06's Renovate and peer-group rules
to the template repository's own oss-kit Dependabot setup, then found that the
new exact Gemfile pin broke the production Docker build because `.ruby-version`
was copied too late. The Dev Container also used floating feature tags.

**Root cause.** The milestone description claimed the whole of WF-06 even
though owner decision 2 makes the WF rules govern the adopted app, not the
template repository's own process. The Gemfile and Dockerfile changed in
separate pull requests, so CI did not build the production image and missed
the regression.

**What changed.** Dependabot now updates one package per pull request; the
adopted-app Renovate payload is deferred to the template milestone. Every gem
is exact-pinned and Ruby comes from `.ruby-version`. Dev Container features are
exact-versioned. The production Dockerfile copies `.ruby-version` before
`bundle install`. The milestone description now says WF-06 runtime-pin
checkpoint.

**Spec feedback.** WF-06 should state explicitly whether it governs the
template repository's own dependency bot or only the adopted app. OPS-09 should
say that Dev Container feature tags need exact versions, not just the base and
database images. Related IDs: WF-06, OPS-09.

## 2026-11-12 — v0.5.0 — issue #50

**What happened.** The gate audit found the production image no longer built:
the frontend moved to Vite, but the Dockerfile had no Node/npm and the
repository had no `bin/vite`. It also found Kamal's `asset_path` still pointed
at Propshaft.

**Root cause.** The baseline conversion split frontend wiring from the
production image. `bin/ci` runs `npm run build` on the host, so it did not
exercise `assets:precompile` inside the image, and no CI job built the image.

**What changed.** The image now copies pinned Node/npm from the official Node
image, runs `npm ci`, includes `bin/vite`, excludes development and test gems,
and removes `node_modules` after precompile. CI builds the production image.
Kamal asset bridging points at `/rails/public/vite`. The image builds, boots,
and serves `/up`, `/` and its Vite assets.

**Spec feedback.** ARCH-01 and OPS-06 should state that the production image
build is part of the baseline gate, not only the later operations milestone,
because the frontend build can break it. Related IDs: ARCH-01, OPS-06.

## 2026-11-12 — v0.6.0 — issue #65

**What happened.** The gate needed three audit rounds. The first found that the
skip check only scanned fixtures, the pin/action/workflow checks were text
scans that ordinary YAML or Gemfile forms could bypass, and canary coverage was
too shallow. The second found regressions in duplicate action comments, a
guarded release checkout, path gems and quoted YAML keys.

**Root cause.** Guards that read text instead of the parsed source, and a
canary harness that only asserted one substring per guard. The initial
milestone also claimed the checks without running them against the real tree.

**What changed.** The skip check runs on the real RSpec and frontend tests.
Pins evaluate the Gemfile and gemspecs through Bundler. Actions are parsed from
YAML, comments are checked per line, and the workflow policy checks parsed
triggers, every checkout/run step and a job/scope allow-list. The canary
harness now checks 18 cases, including full pins. Release metadata and lessons
remain part of the gate.

**Spec feedback.** TS-07 should say a guard with several sub-rules needs a
canary for each sub-rule, not one fixture per script. WF-07 should allow the
semantically equivalent double-quoted guarded-release `if:` form. Related IDs:
TS-05, TS-07, WF-06, WF-07.

## 2026-11-12 — v0.7.0 — issue #94

**What happened.** The gate found the TypeScript clone detector was a no-op
because every engine TypeScript file was a one-line file below jscpd's minimum
size, growth omitted core constants and domain budgets, fan-in counted every
non-kernel engine as a product module, and the public-interface skill omitted
rule IDs.

**Root cause.** New guards were wired before there was enough engine code to
exercise them, and the growth/fan-in scripts were written against the current
skeleton rather than the engine kinds.

**What changed.** The engine public files are multi-line and the clone scan is
scoped to public/domain/forms/hooks/gateways/policies. Growth checks public
constants and domain-engine surfaces. Fan-in counts only engines with a
registry entry. The skill cites ARCH-05, ARCH-08, ARCH-09 and GEN-05. Graph and
privacy canaries plus clone-pair calibration are carried to #102.

**Spec feedback.** TS-07 should say how a guard behaves when it currently has
no eligible input, and ARCH-12 should say whether an empty product-module set
is a pass. Related IDs: ARCH-05, ARCH-12, TS-07.

## 2026-11-12 — v0.8.0 — issue #109

**What happened.** The v0.8.0 gate needed three audit rounds. Round 1 found the
base controller could not authorize or deny, the home page skipped
`verify_authorized`, `Urls` called non-existent route helpers, props read
`Current` through the policy, locale redirects dropped the path and query, and
the new registry and guard checks were incomplete. Round 2 found the app-route
reservation was dead at boot and would self-reject once routes loaded, the
legal graph canary created an illegal design_system → core edge, the callback
spec did not pin the chain, and the fan-in fixture did not exercise the kernel
exclusion. Round 3 found the round 2 route fix hid a genuine app route by
subtracting every module's first path segment.

**Root cause.** The kernel pieces were built and tested one at a time; some
tests used hand-built doubles that did not match the real Rails route and
callback shapes, and the first graph canary proved only the negative cases.

**What changed.** `pundit_user` and a 403 `auth.forbidden` rescue; `HomePolicy`
and an authorized home page; props policies built with `context.permissions`
and an empty set fallback; mounted-engine `_path` helpers; locale redirects
that preserve path and query; middleware position and exempt-path specs;
route-aware registry validation from the middleware with only module keys
excluded; exact symbol callback-chain pinning; isolated grant-shape specs; a
capability reason that distinguishes a disabled flag from a policy denial;
growth counting indented constants; fan-in ignoring kernel engines; a required
canary-script meta-check; and legal graph counterparts. Permission manifest
compilation is carried to the module-generator milestone as #124.

**Spec feedback.** ARCH-06 should say when the app-route reservation runs,
because Rails loads routes after engine initializers. TS-07 should say whether
a legal graph counterpart may add a temporary dependency to an existing engine
or must use a throwaway engine. BE-02 should say whether a forgotten
`authorize` is `auth.forbidden` or a separate developer-facing error.
Related IDs: ARCH-06, BE-02, TS-07.

## 2026-11-12 — v0.9.0 — issue #135

**What happened.** The v0.9.0 gate needed three audit rounds. Round 1 found the
client never switched i18n, the home copy was hardcoded English, every error was
JSON, and the new contract/i18n checks accepted blank values, missing engine
catalogs, numeric ids and stale generator outputs. Round 2 found the
asset-version spec was only sequential and the partial-reload guard still missed
a multi-line array.

**Root cause.** The first pass proved helpers directly instead of the request
and page path, and the text-based guards modeled a line rather than the
formatted value. The i18n generator also validated a locale after extracting
the namespace, so a blank string returned before the blank check.

**What changed.** The resolver awaits the locale before loading a page; home
copy lives in the catalogs; errors render the shared page for Inertia/HTML;
blank/missing/plural/percent i18n cases fail; the locale enum and string-id
guard are generated; generators are root-aware and stale-safe; boundary guards
scan values and multi-line arrays; missing translations raise; the asset
version has a threaded spec; stale versions get 409; the shared budget is
measured through a request; the design-system namespace loads; and `add-copy`
names its rules. The dummy engine is carried to #146.

**Spec feedback.** CT-03 should say whether generators delete orphan outputs in
generate mode or only fail in check mode. CT-08 should say whether every engine
must ship a catalog even when it has no UI copy. CT-04 should say whether a page
schema that includes `sharedPropsSchema` satisfies the layout parse.
Related IDs: CT-03, CT-04, CT-08.

## 2026-11-12 — v0.10.0 — issue #155

**What happened.** The v0.10.0 gate needed three audit rounds. Round 1 found
absolute paths could reach any host, the response cap ran after full buffering,
a public cache accepted viewer data, a viewer gateway accepted a service
provider, the deadline/bulkhead/executor promises were only configuration, 4xx
opened the breaker, config values were unvalidated and loaded after eager load,
there was no transaction guard, and the connection spec compared the wrong
values. Round 2 found the streaming deadline, retry deadline, bulkhead release
and truncated-body checks still wrong. Round 3 found the truncation check
rejected legitimate HEAD, 304 and compressed responses.

**Root cause.** The first pass wrote primitives and happy-path specs without
proving the unsafe and bodyless cases, and several guard objects were created
per client instead of per upstream.

**What changed.** Path validation, streaming deadline and cap, shared bulkhead,
deadline-aware retries, transaction guard, validated/frozen config, core-owned
`config.x`, production URL requirement, real connection arithmetic, token-kind
checks and bodyless-response handling. The remaining evidence and wiring are
carried to #165; the dummy engine stays in #146.

**Spec feedback.** BE-05 should say which responses may omit a body when
checking `Content-Length`. BE-16 should say whether a gateway owns one client
for its lifetime. BE-21 should name the Puma thread source explicitly.
Related IDs: BE-05, BE-16, BE-21.

## 2026-11-13 — v0.11.0 — issue #186

**What happened.** The v0.11.0 gate needed four audit rounds. Round 1 found the
signed-in page crashed, the sign-in form had no CSRF token, refresh and dead
sessions were not handled, the CSP nonce was empty, production cookie deletion
was insecure, grants never went stale, and dark modules were still reachable.
Round 2 found a 401 refresh returned 200, production host authorization was
off, and mounted-engine gating read an engine-relative path. Round 3 found the
takeover fence logged the successor out; round 4 passed.

**Root cause.** The first pass tested happy paths and a unit-shaped path that
production never produces, and treated "clear the session" as one outcome for
both a dead session and a lost refresh race.

**What changed.** Rotation and clear-history, a real CSRF token, single-flight
refresh with a version fence and one token/grant write, idle/expired cookie
cleanup, per-request CSP nonces, `form-action 'self'`, production SSL/hosts/`/up`,
`Modules.for_path` over the original full path, and a lost race that returns the
successor token instead of revoking the session. Remaining evidence and SEC-15
generation fencing are carried in #185.

**Spec feedback.** SEC-03 should say whether a refresh writes tokens only or
tokens and grants together. SEC-15 should name the 403 staleness mark and its
concurrency test. SEC-13 should name the exact `/up` and host-authorization
expectations. Related IDs: SEC-01, SEC-03, SEC-05, SEC-06, SEC-09, SEC-13, SEC-15.

## 2026-11-13 — v0.12.0 — issue #220

**What happened.** The v0.12.0 gate needed three audit rounds. Round 1 found two concurrent first claims could both write, real upstream 422/409 never reached the 303 form flow, no audit trail existed, a signed export URL reached the log, the download producer lost `Current`, and several matcher/format/migration checks were shape-only. Round 2 confirmed the write races and audit fixed but found the followed Active Storage request still logged the signed URL. Round 3 passed after exports streamed through core.

**Root cause.** The first pass tested hand-built error objects instead of the real client, treated a shape check as proof of a matcher, generated "previous release" fixtures with the new code, and left concurrency specs that could pass with the fence removed.

**What changed.** First-claim fencing, real 422/409/503 request specs, an append-only `core_audits` table and recorder, a streamed export path with no signed URL, `Current` in the download producer, a bounded queue, computed field codes, and an outside-folder patch canary. Remaining matcher, fixture, migration and concurrency depth is carried in #219.

**Spec feedback.** TS-02 should define each matcher's exact inputs and failure output. SEC-16 should say where the previous release's fixtures come from and how a tag folder is bootstrapped. BE-18 should choose between a signed redirect and log-safe streaming. Related IDs: BE-13, BE-15, BE-18, BE-23, SEC-16, TS-02, TS-10.

## 2026-11-13 — v0.13.0 — issue #238

**What happened.** The v0.13.0 gate needed two audit rounds. Round 1 found every page rendered two layouts, the required locale/time-zone provider was missing, and date input either threw from `fromPlain` or accepted impossible dates such as `2026-02-31`. Round 2 passed after the fixes and round-trip tests.

**Root cause.** The resolver both rendered a layout and assigned it to Inertia, which applies layouts itself; the locale work stopped at a `lang` attribute; and the form sent person input through a factory designed for invariants.

**What changed.** One layout assignment, an `I18nProvider` with calendar/time zone, non-throwing date issues for invalid and impossible dates, a validating `DateField`, copied plain input/output, and round-trip tests for every boundary class. The remaining matcher, compiler-proof, URL-guard, bundle and date-field depth is carried in #219.

**Spec feedback.** FE-02 should say whether the resolver or Inertia applies the layout. FE-14 should name the provider contract. OOP-03 should name the invalid-date codes and the boundary copy rule. Related IDs: FE-02; FE-14; OOP-03; OOP-05; OOP-10.

## 2026-11-13 — v0.14.0 — issue #249

**What happened.** The v0.14.0 gate needed three audit rounds. Round 1 found the announcer focused on first load and announced the wrong text, the flash region was inserted with its message, the error boundary was app-local and reported to a missing route, the chart crashed from missing ECharts components, controls were native HTML, and new copy was hardcoded. Round 2 found the announcer compared the already-updated path, so no navigation was ever announced, and Dialog was hand-rolled. Round 3 passed.

**Root cause.** The first pass checked presence rather than the event contract, and the e2e screenshot test waited for a button before the lazy chart had a chance to crash.

**What changed.** A path-ref announcer with history/query/hash rules, an always-mounted flash region, a design-system boundary with reset/retry/ids/CSRF reporting, modular pie-chart ECharts, React Aria controls and modal, localized en/th copy, and a test-env e2e run against built assets. Remaining catalog, declaration, lint and guard depth is carried in #219.

**Spec feedback.** FE-13 should name the Inertia event ordering and the initial/history semantics. FE-15 should name the reporter contract and last-resort boundary. TS-11 should say which assets and locale screenshots the baseline covers. Related IDs: FE-07; FE-08; FE-13; FE-15; TS-08; TS-11.

## 2026-11-13 — v0.15.0 — issue #260

**What happened.** The v0.15.0 gate found a generated module that did not boot, a post-write step that ignored failures, no rollback outside the engine folder, broken TypeScript/errors checks, hardcoded locales/namespace, a locale-shaped name accepted, and an invalid permission manifest. Round 2 passed after the generated engine was loaded from `config/module.rb`, the post-write steps raised and restored root files, and the domain/module skeletons were completed.

**Root cause.** Generator specs stubbed post-write and never booted a real engine; the registry entry lived in an engine initializer that ran before core autoloading; and token substitutions copied contracts instead of reading them.

**What changed.** App-level module loading, booted module/domain verification, `run_step` failure propagation, tree snapshots/restore, design-system/locale/typecheck skeletons, direct permission manifests, and name normalization/validation. The permission compiler (#124), Prettier, real-smoke CI and adoption namespace are carried in #219.

**Spec feedback.** GEN-09 should name the exact generated root files a rollback restores and whether a rolled-back CLI exits non-zero. GEN-03 should name the gem-name/namespace rules during adoption. Related IDs: GEN-01; GEN-03; GEN-05; GEN-09; ARCH-06.

## 2026-11-13 — v0.16.0 — issue #267 (gate)

**What happened.** The v0.16.0 gate (GEN-02/GEN-04/GEN-06/TS-06) passed with no S1 and four S2 findings carried into v0.17.0 (#219). Generator smoke (`script/ci/generator_smoke`) and CI wiring were completed and made green in #279, but page/move/rename generators still only partially satisfy the full slice and release-compatibility requirements.

**Root cause.** End-to-end smoke proved the happy path (create/verify/move/rename/verify) before dedicated generator specs, legacy-URL/permission pinning specs, and full GEN-02/GEN-06 behaviors (root-route reassignment, legacy table-prefix/constant metadata and ratchets, trigger/skip exactness) were complete.

**What changed.** Posted gate traceability/audit on #267, recorded S2 carries in #219, added lessons-learned entry, and bumped `VERSION` to `0.16.0` for release. `bin/ci` and generator smoke are green.

**Spec feedback.** GEN-04/TS-06 could clarify whether the smoke skip must be declared as a job-level `if:` when the job always runs a cheap decide step with an explicit skip reason. GEN-06 could spell out the minimum evidence for `legacy_paths` redirect and permission-key stability (request-spec shape). Related IDs: GEN-02, GEN-04, GEN-06, TS-06.

## 2026-11-13 — v0.17.0 — issue #287

**What happened.** The SEC-16 carry-over found that the v0.16.0 format fixtures had been generated by the then-current code after the release rather than from the released tag, and the compatibility spec only created them back through the current writers. It did not prove a previous-release row and a current-release row could be read from the same tables, and it did not reject an unreadable format version.

**Root cause.** The release step that runs `bin/rails formats:dump` was treated as a file-generation step instead of part of the release contract, and the spec exercised the writer path instead of the production readers.

**What changed.** Regenerated `spec/fixtures/formats/v0.16.0/` from tag `v0.16.0` in a clean worktree, added `PersistedFormatsReader` to load a folder through the current readers and refuse unsupported versions, expanded the spec with previous/current mixed-release reads and an unsupported-version canary, and added `bin/rails formats:check` to the CI gate. No guard, budget, or ratchet was loosened.

**Spec feedback.** SEC-16 should say which tag's code generates a release's fixtures when the release pull request is prepared, and whether the compatibility spec loads the latest folder or the N-2 window. Related IDs: SEC-16; TS-01; WF-05.

## 2026-11-13 — v0.17.0 — issue #291

**What happened.** The TS-02 carry-over found that the page matchers proved the wrong things: `have_resolvable_hrefs` accepted any route-recognizable path instead of the paths Rails built, `match_policy_capabilities` checked the shape of `can` rather than the policy method and grant matrix, and `be_within_props_budget` never required the maximum page size. The budget matcher also counted session refreshes against the page's upstream budget, and a page could render a different component than the page key under test.

**Root cause.** The matchers reimplemented weak approximations in the test support layer, and the request flow did not expose `Urls#built` or the props object to a request spec. The per-upstream budget lookup also used symbol keys against a YAML hash with string keys, so any upstream call would have failed the budget.

**What changed.** `BaseController#render_page` records the built URLs and, for a `PageProps`, the props object in the request env. The matchers now compare the component with the page key, require every href path to be in `Urls#built`, compare `can` with `CapabilityMap` over the declared policy methods and flags, enforce `ListQuery.max_per_page` and `data.items` length for paginated pages, and count `session_refresh`/`auth`/`resend` upstream notifications separately from page calls. Added `spec/core/page_matchers_spec.rb` with mutation-style canaries, fixed the string-key budget lookup, and made `pages:check --matchers` reject records for page keys that have no contract.

**Spec feedback.** TS-02 should name the request-env capture seam for `Urls#built` and the props object, and say that the paginated list is `data.items`. It should also say whether `paginated: false` is represented only by a `null` pagination. Related IDs: TS-02; CT-02; BE-04; BE-16; ARCH-10.

## 2026-11-13 — v0.17.0 — issue #296

**What happened.** The SEC-09/SEC-13/SEC-14 carry-over found that the body-limit 413 returned before the controller stack and carried neither the request/trace ids nor the security headers, that `Current.trace_id` only ever fell back to the Rails request id, and that upstream path validation rejected literal `..`, `/`, and `\` but not their percent-encoded forms.

**Root cause.** The limit is a Rack middleware response, so controller callbacks and `default_headers` do not run for it. The path check split the raw string before decoding.

**What changed.** Added `TraceMiddleware` after `ActionDispatch::RequestId`, moved `BodyLimit` after it, and made the 413 payload and headers self-contained. `UpstreamClient#validate_path!` now rejects `%2e`, `%2f`, `%5c`, and `%00` before any call. Request and client specs pin the ids, headers, and traversal cases.

**Spec feedback.** SEC-13 should name the exact headers a middleware response must carry. SEC-14 should say whether encoded separators are rejected or decoded before validation. Related IDs: SEC-09; SEC-13; SEC-14; OPS-02.

## 2026-11-13 — v0.17.0 — issue #299

**What happened.** The BE-22/deploy-preflight carry-over found that `StrongMigrations.statement_timeout` (5 minutes) exceeded `deploy_timeout` (120 seconds), so a boot migration could outlive the deploy that runs it. The preflight also checked only that `.kamal/secrets` was untracked; it did not require the secret names or the daily advisory workflow.

**Root cause.** The two timeouts were configured in different files with no relation test, and the preflight was a tracked-secret check rather than a deploy-contract check.

**What changed.** Set the statement timeout to 2 minutes, added a migration guard spec that reads `deploy_timeout` from `config/deploy.yml` and a concurrent-index expand/contract fixture, and taught the preflight to require `RAILS_MASTER_KEY` in `.kamal/secrets` (or its example) and in `env.secret`, plus the scheduled advisory workflow. The canary now covers the unlucky secret file.

**Spec feedback.** BE-22 should name whether the statement timeout equals or is merely bounded by `deploy_timeout`. OPS-06 should name the exact secret names a preflight must see. Related IDs: BE-22; OPS-06; WF-05.

## 2026-11-13 — v0.17.0 — issues #306–#308, #313

**What happened.** The GEN-08 examples landed after the independent gate audit found S1s: the v0.16.0 format fixture had been given an example job row (making a kernel compatibility check depend on an example engine), the removal job patched that fixture, and the example export CSV was formula-injectable and silently capped at 100 rows. The audit also found hardcoded English copy, an ungated edit link, dropped pagination/filter query state, an optional edit version, and a non-idempotent export POST.

**Root cause.** The examples were built as a feature slice, while GEN-08 treats them as removable teaching code. The format fixture and the export job were treated as ordinary feature code rather than as kernel-adjacent proof.

**What changed.** The format guard now excludes `engines/example_*` job classes (GEN-08 wins over SEC-16 for removable examples) and the v0.16.0 fixture is unchanged from its tag. The removal job deletes the examples and runs `bin/ci` without editing kernel fixtures. The export job now pages through the filtered collection and escapes CSV fields, the examples use their locale catalogs and `can`, pagination/filter links preserve query state, update requires a version, export uses `IdempotencyClaim`, and the show edit link is capability-gated. Remaining example-depth S2s (browser flow, shared `formatMoney`, root TypeScript example-import scope) are carried in #314.

**Spec feedback.** GEN-08 should say whether example-engine jobs are part of the kernel persisted-format fixtures, or explicitly exempt them. It should also say whether examples need a browser flow when the template's Playwright config only names design_system. Related IDs: GEN-08; SEC-16; CT-08; FE-11; BE-15; TS-01; TS-07.

## 2026-11-13 — v0.18.0 — issue #317

**What happened.** The first example_orders browser journey found two runtime gaps that the request specs could not see: the deferred chart block raised `NameError` on every deferred reload, and a conflicting edit returned a base error in props that no screen rendered.

**Root cause.** Inertia evaluates a deferred prop block with `instance_exec` on the controller, so a block that calls an instance method of the props object loses that receiver. The edit and new screens passed only field errors to the form fields, and the request specs asserted `props.errors.base` rather than a visible state.

**What changed.** The index props compute the chart data before passing a block that closes over the value; the order form renders a base error with a test id on both new and edit; the browser flow signs in through the real form, reads the form token from the rendered page, asserts the PATCH carries it, hits the 409, and recovers with the fresh version. A stateful fake upstream serves the committed fixtures during `script/ci/e2e`, which now runs Rails with `E2E_SERVER=1` (CSRF on) and removes the BFF-owned test rows after the run.

**Spec feedback.** TS-03 describes the fake upstream being mounted in the app, while this flow runs it as a separate Rack process; the spec could name the allowed process boundary for a browser-only upstream. Related IDs: GEN-08; TS-01; TS-03; BE-13; BE-15.

## 2026-11-13 — v0.18.0 — issue #321 (gate)

**What happened.** The independent v0.18.0 gate found S1s before release: a throttle or CSRF failure stopped before `assign_request_context`, so its error page and report lost the request and trace ids; the CSRF report was labelled `unexpected` instead of `request.csrf_failed`; sign-in refusals were handled without a `Rails.error` report; and the production route checker let an allow-listed multi-verb, `Proc`, redirect or non-registry mount route pass. It also found S2s in the real route-walker's mount handling and in `legacy_paths` double slashes.

**Root cause.** Throttles are prepended before every controller callback (BE-12), so request context must also be available before them. The route checker compared the allow-list before checking whether a route kind could be classified, and the walker could not tell a registry engine from an arbitrary mounted engine. `legacy_paths` keys already carry a leading slash, so string concatenation produced `//`.

**What changed.** `TraceMiddleware` now sets `Current`'s request id, trace id and sampled bit before any controller callback; early error paths share `trace` before rendering. CSRF failures have their own rescue handler and report `request.csrf_failed`. Sign-in refusals report through the same `ErrorReporter`. The route walker receives the registry engines, marks any other engine mount unknown, and `ProductionRoutes.check` rejects unsupported or disallowed kinds before allow-list matching; the canary covers allow-listed multi-verb, `Proc`, redirect and fake-mount routes, and the walker/legacy-path cases have unit specs. OPS-04 remains a SHOULD: the implemented series cover request rate/latency, upstream calls/time, catalog errors, refreshes, dropped grants, jobs and pool gauges; dashboards, alert routing, circuit-breaker/bulkhead, CSP and database dead-tuple/HOT series are deployment-monitoring work, recorded here as the reason rather than silently omitted.

**Spec feedback.** OPS-02 should state that throttles and CSRF failures must publish the ids before controller callbacks, and SEC-12 should say whether an allow-listed route whose kind is `Proc`, redirect or multi-verb can ever pass. OPS-04 should name which series are mandatory for a SHOULD and where dashboards/alerts live. Related IDs: OPS-01; OPS-02; OPS-03; OPS-04; OPS-05; SEC-12.

## 2026-11-14 — v0.19.0 — issue #333 (gate)

**What happened.** The independent v0.19.0 gate found S1/S2 issues the feature
pull requests had missed: the role bootstrap script ran before the tables it
granted on, so it aborted on a fresh database, and it never gave the migration
role ownership of the tables a v0.18.0 database already had, so `db:prepare`
as the migrator could not run the expand migration. The runtime role kept
`UPDATE`/`DELETE` on the legacy `core_audits` table, and a rollback copied
every already-copied audit row into `core_audits` a second time. The
production credentials file was missing, the pgBackRest stanza pointed at the
PostgreSQL 17 data directory, #336 had rewritten the v0.18.0 format fixtures,
and the Dev Container workflow did not rebuild when `mise.toml` or the npm
lockfile changed.

**Root cause.** The role work was specified from the finished state (both
roles, both audit tables) while the expand release runs with a pre-existing
database and a legacy table. Source-shaped specs (`include "REVOKE ..."`)
proved the text rather than the PostgreSQL privileges. The production
credentials contract was described in the spec but no release-owned file was
created. The Dev Container workflow copied the `paths` filter from the spec's
example even though its Dockerfile consumes root-level pin files.

**What changed.** The role script is re-runnable, creates the roles when
missing, transfers ownership of existing tables and sequences to the migrator,
uses the database's own name, sets default privileges, and restricts
`core_audits` as well as `core_audit_events`. A real-database spec creates a
scratch database, runs the script twice, and checks ownership and every
privilege; a second spec runs the expand migration up and down against a
v0.18.0-shaped table and proves no row is duplicated. The rollback uses a
`NOT EXISTS` copy, and `restrict_grants!` covers the legacy table while it
exists. `config/credentials/production.yml.enc` is committed with placeholder
values (key never committed); the pgBackRest path is the pinned image's
`/var/lib/postgresql/18/docker`; the v0.18.0 fixtures are restored from tag
`v0.18.0` and v0.19.0 is dumped from this release; the Dev Container workflow
also watches `mise.toml`, `package.json`, and `package-lock.json`.

**Spec feedback.** OPS-09's literal filter (`paths: [".devcontainer/**",
"!.devcontainer/image_digest"]`) contradicts the same rule's requirement that
the image install Node and npm from `mise.toml`; proposed wording: "also
trigger on the root pin files the image Dockerfile copies (`mise.toml`,
`package.json`, `package-lock.json`)". OPS-08 should say that the role script
runs before the first `db:prepare`, is re-runnable, and transfers ownership of
existing tables during the expand release. OPS-06 should say whether the
template commits placeholder production credentials or expects the adopter to
create the file. Related IDs: OPS-06; OPS-07; OPS-08; OPS-09; SEC-16; ARCH-13.

## 2026-11-14 — v0.20.0 — issue #345 (gate)

**What happened.** The independent v0.20.0 gate found S1s the feature pull
requests had missed: the ratchet check read only the root `config/ratchets.yml`
and ignored every engine ratchet; CODEOWNERS did not own
`config/production_routes.yml`, `spec/enforcement/`, or the engine
`package.yml` files, so the guard check passed them; `release --check` passed
a `VERSION` whose tag already existed; the release check was wired into local
`bin/ci` but not into a GitHub CI job; the scheduled `repo_rules` compared
only the branch ruleset; and `docs:check`/`docs:canary` were not GitHub CI
steps. It also found stale milestone-triggered release wording in `README.md`,
`CONTRIBUTING.md`, and the implementation protocol.

**Root cause.** Each feature PR tested its own happy path. The gate is the
first place that combines the checks: a required check that reads only one of
several ratchet files, a CODEOWNERS file that does not cover the whole guard
list, and a local gate step that has no CI counterpart all pass their own
canaries.

**What changed.** `script/ci/ratchet` aggregates the root and every engine
ratchet, keyed by file; CODEOWNERS covers the missing guard paths; the release
check fails an existing tag, a missing format folder, or a locale placeholder,
and a `script/ci/release_check` wrapper runs it only when `VERSION` changed,
with a GitHub CI step and the tags fetched; the
scheduled `repo_rules` compares both exports; `docs:check` and `docs:canary`
run in the CI test job; the release order is documented as merge → release
workflow → confirm → close milestone; the canaries cover engine ratchets,
canary fixtures, tag rulesets, and both release paths. The gate also found
that WF-04 had no review-gate issue template despite the milestone naming it;
`.github/ISSUE_TEMPLATE/review_gate.yml` now carries the severity table, the
two-round limit, the evidence requirement, and the person's sign-off.

**Round 2.** The independent re-audit found more gaps in the workflow payload:
CI did not run on `merge_group` and `affected` ignored the merge-group base
SHA; CODEOWNERS left the root `package.yml` and parts of the kernel
uncovered; the ratchet canary raised the root and engine counts together, so
it did not prove engine aggregation; the pull request and release canaries
ran only locally; `repo_rules` compared the tag rules but not its
`refs/tags/v*` scope; and the review-gate form did not prompt the whole-slice
review areas. CI now runs on `merge_group`, uses its base SHA, owns the whole
kernel and root package, runs the pull request and release canaries, and
compares the tag conditions; `ratchet_canary` has an engine-only rise; the
review-gate form asks for bugs, edge cases, security, performance,
accessibility, and documentation. Two S1 findings are carried to v0.21.0:
the single-owner guard approval fallback and the missing
`script/ci/ratchet --update`/scheduled lowering job (#354, #355). CT-09's
envelope table in the read-only spec copy is not a finding; #356 records the
spec question, and the generated table lives in `docs/contracts.md`.

**Single-owner fallback.** This repository has one CODEOWNERS owner, so an
owner-authored PR cannot receive an independent approval. `guard_approval`
records the guard files and passes only when the sole owner is the PR author;
a non-owner author still needs that owner, and a repository with a second
owner requires a real approval. This is the spec's fallback for a repository
that lacks code-owner review; #347 asks the owner to add a second owner and
apply the ruleset, and #355 tracks the finding. It is not used for ratchet
rises.

**Spec feedback.** WF-03 should name the single-owner case explicitly.
WF-05 should say the VERSION check runs only when VERSION differs from the
merge base; otherwise the latest release's own tag makes the check fail.
CT-09 should state that a pre-release repository may stage paths owned by a
later milestone in a list that fails when the path lands. Related IDs:
CT-09; WF-03; WF-04; WF-05; WF-07; TS-07.

## 2026-11-14 — v0.21.0 — issue #354 (ratchet update)

**What happened.** The v0.20.0 gate carried the missing `script/ci/ratchet
--update` and its scheduled lowering job. Implementing the update showed that
the committed `skipped_tests: 0` is below the six annotated skips in the
repository: a scheduled job cannot raise it without an owner, so it reports
the rise and lowers only the counts that fell. The scheduled workflow must
open its pull request with a GitHub App or personal token; a pull request
opened with the workflow `GITHUB_TOKEN` does not start CI.

**Root cause.** The ratchet check was written as a comparator first; the
first delivery did not add the counting side that maintains the ceilings. The
existing skipped tests were never counted into the ceiling.

**What changed.** `script/ci/ratchet_counts.rb` computes the frontend
disable/no-memo counts, Ruby `rubocop:disable`, annotated skips, page-budget
overrides, legacy table prefixes/constants, and the clone baseline through
`script/ci/clones`. `--update` writes only falls and reports rises without
raising them; `--no-clones` keeps the canary fast. `template/.github/workflows/ratchet.yml`
runs daily and opens one lowering pull request; it uses
`secrets.RATCHET_TOKEN` when set. Canaries cover a fall, a rise, and the
setting-preserving write. #363 tracks the stale skip ceiling; #364 tracks the
app token.

**Spec feedback.** WF-03 should say that `--update` reports a rise instead of
failing when the committed ceiling is stale, and that the scheduled workflow
needs a token that can trigger CI. Related IDs: WF-03; TS-05; ARCH-05.

## 2026-11-14 — v0.21.0 — issue #361 (gate)

**What happened.** The independent v0.21.0 gate found one S1 and six S2s in
the new template and updater. Round 1 fixed the N-1 commit identity (#368),
the app-owned names and docs (#369), and the `.github`/conflict state in the
updater (#370). Round 2 found that the N-1 proof would fail once `VERSION`
moved to 0.21.0: the updater did not carry the app-owned specs, tasks,
packaging and container files whose names #369 had changed. It also found
app-owned `rafelo` names left in two documents and a `--continue` false
positive on a Markdown setext separator; #371–#373 fixed those. Round 3 found
one regression from #373: a partially resolved marker (only `<<<<<<<` or
only `>>>>>>>`) no longer blocked `--continue`; #374 fixed it and added the
four partial-marker cases. No S1/S2 remains.

**Root cause.** The template renderer and the updater kept two hand-written
lists of what follows the app name, so #369 changed the copied files but not
the default update paths. The N-1 branch is skipped until `VERSION` names a
release whose predecessor has the payload, so feature CI at 0.20.0 could not
see the break; only an explicit `ADOPTION_VERSION=0.21.0` run did. The first
conflict-scan fix then over-corrected: requiring a full marker pair let a
partially resolved conflict through, while treating any seven-character
separator as a marker blocked ordinary Markdown.

**What changed.** `bin/kernel_update` now updates `spec/config`,
`spec/requests`, `spec/support`, `spec/tasks`, `lib/tasks/restore.rake`,
`config/storage.yml`, `package.json`, `package-lock.json`, `.devcontainer`
and `Dockerfile`; the source documents use the `acme` placeholder for
app-owned image, stanza, repository and database names; `--continue` requires
no `<<<<<<<` or `>>>>>>>` line (a lone `=======` is not a conflict) and
ignores `public/vite*` paths; the render spec asserts the rendered docs;
`ADOPTION_VERSION=0.21.0 script/ci/adoption` proved the v0.20.0 → 0.21.0
update before the release. S3 notes are in #375; the single-owner guard
finding (#355) is carried to v0.22.0.

**Spec feedback.** GEN-07 should say that a kernel update includes the
app-owned files whose names the template renders (config, specs, tasks,
packaging and container files), or name them in the update list; otherwise
the N-1 proof and the "adopter owns the kernel" rule pull in opposite
directions. GEN-07 should also define a conflict as a remaining `<<<<<<<` or
`>>>>>>>` line, not a lone `=======` separator. Related IDs: GEN-07; GEN-08;
ADR-27; ADR-28; WF-03.

## 2026-11-14 — v0.22.0 — issue #379 (skills audit)

**What happened.** The final skills audit read the nine shipped skills (the
request workflow and eight task skills) and all 49 `oo-*` pack skills, then
compared them with the final rules and the code as built. It found drift in
six task skills and sixteen places where the pack's general advice contradicts
a project rule or ADR. The vendored pack was not edited.

**Root cause.** The task skills were written before the generators and kernel
settled, so a few paths and rule IDs described the intended shape rather than
the generated one. The pack assumes a local domain model that owns its business
rules and stores aggregates; Rafelo is a BFF whose upstreams own the business
data and rules, whose engine boundaries decide code ownership, and whose React
is functional with immutable TypeScript classes only in `domain/` and `forms/`.

**What changed.** `add-design-system-component` now names the real flat
component path, both export files, the catalog page, and the committed Playwright
snapshots. `add-read-page` and `add-write-action` now put fixtures under the
engine's `spec/fixtures/upstream/` and cite BE-03, BE-06, and CT-08; the
irrelevant BE-11/BE-22 citations are gone. `add-module` now separates what a
product module gets from what a domain engine gets and no longer claims the
domain generator writes permissions, errors, budgets, or ratchets. `add-copy`
and `expose-public-interface` follow the standard skill shape. `docs:check` now
fails an `ai_instruction_files` entry that matches no file and a `SKILL.md`
whose front matter is missing, whose `name` differs from its directory, or
whose `description` is empty; `docs:canary` proves all four cases (32 cases).

**Pack advice that the rules replace.** Each row names the pack skill and rule,
then the project rule that wins and how the project resolves it. The root guide
already states that a rule or ADR wins over the pack.

| Pack advice | Project rule | Resolution in the project |
| --- | --- | --- |
| `oo-assigning-responsibilities` 5, `oo-placing-domain-logic` 2, `oo-layering-the-system` 1–2, `oo-designing-repositories` 1–2/5, `oo-taming-persistence` 4: send each request to a use-case object, load aggregates through repositories, and open one unit of work per use case. | ADR-05; BE-01; BE-10; BE-20 | The controller action is the use case: authorize → gateway → props → render. Reads use props/query objects; upstreams use gateways returning `Data` value objects. There is no repository, application-service, or unit-of-work layer; a new layer needs an ADR. Local BFF writes may use their own transaction, never around an upstream call. |
| `oo-design` design-loop step 3 (`oo-layering-the-system` 2, `oo-placing-domain-logic` 5): put the business rules in an entity, value object, or domain service. | ARCH-03; OOP-08; ADR-01 | The upstreams own business data and rules. Local `domain/` and `forms/` code is only for presentation, derived values, invariants, and instant feedback; ask the upstream instead of mirroring or re-implementing its rules. |
| `oo-constructing-valid-objects` 1/3/4, `oo-encapsulating-state-and-behaviour` 1, `oo-making-illegal-states-impossible` 3, `oo-modeling-values-and-entities` 5, `oo-designing-failure-behaviour` 1/4, `oo-modeling-lifecycles` 2, `oo-placing-domain-logic` 5: a constructor or command rejects invalid input by raising, so a forbidden state cannot exist. | OOP-03; BE-13; FE-15 | Input from a person is never validated by throwing. The form's plain type keeps the raw value, `fromPlain` accepts what its plain type allows, and `issues()` reports stable codes while the field renders. The value type is built only after `issues()` is empty; a server refusal becomes 303 with errors or 422/409, not an unhandled raise. Only invariant violations throw `DomainError`. |
| `oo-designing-failure-behaviour` 3: never one error with a code field that callers test. | OOP-03; CT-06 | `DomainError` carries a stable code, and UI-visible errors use the catalog codes. Callers and the error responder translate codes; there is no class per code. |
| `oo-modeling-values-and-entities` 5 / `oo-deciding-object-or-data` 2/4: a class per form is unnecessary, and a value must reject an invalid state at construction. | OOP-02; BE-13 | A write form gets a form model in `forms/` with its field rules, `issues()`, and payload conversion. Plain wire types stay plain; the form model is the one place that turns person input into a payload. |
| `oo-ruby` 1: write each role contract as one Minitest module. | TS-01; ADR-20 | Ruby is tested with RSpec at every level. A role contract is an RSpec shared example group included by each implementation's spec; no Minitest suite or CI step is added. |
| `oo-reviewing-object-design` 3: a broken pack `Rule.` or `Default.` blocks the merge. | ADR-32; WF-04 | The pack assists a person; it is not a guard. An AI review drafts findings and sets their severity, and the project's P0–P3 gate decides what blocks; a person is asked only in the WF-04 cases. Only an adopted project rule or ADR can block. |
| `oo-working-within-a-framework` 5: in a framework built of functions, keep the rules in functions and never force classes into the code. | ADR-14; OOP-01; OOP-02; OOP-07; FE-04 | React stays functional, and client domain logic stays in immutable classes in `domain/` and `forms/`. Hooks (`useDomainReducer`, `useUiState`) are the bridge; `toPlain()`/`fromPlain()` cross the boundary. |
| `oo-managing-shared-state` 1/pattern/6: share a cache in memory between threads and give a slow dependency an active object with its own thread and queue. | ARCH-13; BE-17; BE-16; BE-11 | Cross-request state lives only in PostgreSQL or Active Storage. Cache through `ScopedCache` with a validated `module:`. Concurrent upstream calls use `Core::Executor`; background work uses Solid Queue. No in-process cache, lock, or active object. |
| `oo-publishing-domain-events` 2–4 and `oo-separating-reads-from-writes` 3/6: record events in the aggregate, publish after commit through an outbox, and project read rows into a second store. | ARCH-03; BE-20; BE-07 | Upstream business changes are not local aggregates, so there is no outbox, event store, or read-model projection for them. Reads go gateway → value objects → props; after-commit work uses jobs. A BFF-owned event or second store needs an ADR and must live in PostgreSQL. |
| `oo-designing-what-to-record` 2: write the audit record as domain data in the same transaction as the act. | OPS-08; BE-15; BE-20 | Core writes exactly one audit row from the write path or the error responder. The row is its own statement; no transaction spans the upstream call, and the audit is not an aggregate in a use-case object. |
| `oo-crossing-system-boundaries` 4: never rename, remove, or retype a contract field; version an incompatible contract. | CT-05; CT-12; ADR-31 | Additive first. A breaking change takes two releases: add the new field, switch the UI, remove the old field later with `!`. Old tabs reload through the asset version; page props do not get a parallel contract version. |
| `oo-bounding-contexts` 3 (shared kernel) and `oo-organising-modules` 4–5 (consumer-owned port): two teams share a model, or the depending module owns the interface and the provider implements it. | ARCH-05; ARCH-08; ARCH-09 | Shared code has exactly one owning engine and is exposed through its public surface; the consumer declares the dependency. No jointly owned shared kernel and no consumer-owned port that reverses the engine graph. If no engine owns the concept, extract a domain engine. |
| `oo-inverting-dependencies` 1–5: put a port beside the domain, make the provider implement it, and wire adapters at a composition root. | ARCH-04; ARCH-08; ARCH-09; ADR-05; BE-01 | The controller action is the composition edge. An engine declares its dependencies in `package.yml` and calls the owning engine's public object directly (a gateway is private; expose what consumers need under `engines/<engine>/app/public/`); there is no port/adapters layer and no separate composition root. A new layer or a consumer-owned port needs an ADR. |
| `oo-testing-object-oriented-code` 7: check the adapter against the real outside system in a few slower tests. | TS-03 | Tests never reach the network. Each upstream has recorded fixtures and an in-process fake; `WebMock.disable_net_connect!` enforces it. A scheduled, non-blocking drift job checks the real system, not a test. |
| `oo-designing-for-testability` 8: add no public field, getter, flag, or method that only tests use. | CT-12 | `AssetVersion.reset!` is a documented kernel test hook and stays. A new test-only public hook needs a person to decide it; the general rule does not silently remove this one. |

The remaining 23 pack skills were read and had no conflict with a project rule
or ADR; the table names every conflict, not every skill.

**Spec feedback.** `14_working_with_ai.md` could say that a pinned general
design pack may assume a local domain model and that the adopter's ADRs decide
where business rules and persistence live; otherwise an agent may treat the
pack's aggregate/repository examples as the target architecture. Related IDs:
ADR-32; ARCH-03; ARCH-05; ARCH-13; OOP-03; BE-01; BE-20; TS-03.

## 2026-11-14 — v0.22.0 — issue #382 (final gate)

**What happened.** The final gate audited the v0.22.0 AI-file changes
(#383–#385), the eight request-workflow trials (#380), and the rule/ADR
traceability table (#381). The independent audit found two release blockers
and four S2 evidence defects. The enforcement matrix names 17 custom cops and
20 ESLint-dependent rules; the repository implements 5 cops and has no ESLint.
The root `AGENTS.md` "Never" bullet said "Put secrets or real personal data in
code, tests, fixtures, logs, or issues" as a positive sentence. The trial
record called trial 3's first push green when it was red, and said no baseline
changed while the design-system trial updated the TS-11 screenshots. The
traceability table cited an empty CT-10 glob and the wrong cop for BE-09. The
`add-write-action` skill said a validation failure re-renders, contradicting
BE-13.

**What changed.** Root `AGENTS.md` now says "Put no secrets or real personal
data in code, tests, fixtures, logs, or issues"; `spec-provenance.md` records
that the gist copy is historical and not loaded. The engine guides cite their
rule IDs and no longer say "once the engine has a test suite".
`add-write-action` says every write outcome, including a validation failure,
redirects with 303 and the translated errors. The trials record marks trial 3's
first push red, records the TS-11 baseline update, defines the supervisor
hand-over, and fixes the adoption wording. The traceability table uses the
matrix statuses, marks each missing cop or ESLint tool as review with #387,
fixes CT-10's glob, and cites the real `Current` path for BE-09. The 49-pack
skill count and the `oo-inverting-dependencies` conflict row are corrected.
The missing cops and ESLint rules are carried in #387; the S3 notes are in
#390.

**Spec feedback.** `09_enforcement.md` should not name a custom cop or ESLint
rule that the template does not ship; mark the rule review until the tool
exists. `docs:check` could fail an unlisted non-`oo-*` skill. The final
traceability table is the place to record a spec-versus-code gap, not to repeat
the matrix's claim. Related IDs: ADR-32; TS-07; CT-09; BE-13; BE-08; WF-06;
ARCH-09; BE-09.

## 2026-11-18 — v0.27.0 — issue #535 (dependency advisory with no patch)

**What happened.** `npm audit --audit-level=high` blocked every gate after
GitHub published GHSA-fc5q-39xc-vjpf / CVE-2026-112366 for `picomatch <= 4.0.7`.
The advisory lists no patched version, `4.0.7` is the latest release, and
`npm audit fix` cannot resolve it. The package is reachable only through
build/test tooling; the production image removes `node_modules` and no Rails
process loads it.

**What changed.** The owner approved a time-boxed exception for exactly that
GHSA and the packages npm reports because of it, recorded in
`config/audit_exceptions.yml` with issue #535 and an expiry of 2026-12-18.
`script/ci/npm_audit` still runs on every `bin/ci` and CI run, prints the active
exception, rejects any other high advisory, rejects an expired or incomplete
exception, and fails once the expiry passes. `npm_audit_canary` proves the
uncovered, expired, missing-issue, missing-expiry, inactive, and empty cases.
`@inertiajs/vite` moved to `devDependencies`, so `npm ls picomatch --omit=dev`
is empty. The exception is removed in the pull request that pins a patched
picomatch or a tree without it.

**Withdrawn (2026-12-01).** GitHub withdrew GHSA-fc5q-39xc-vjpf on 2026-11-18
(also withdrawn in OSV), and `npm audit --audit-level=high` now reports no high
advisory. The exception was removed in its own pull request, so no entry
remains and the audit runs with nothing allowed. A future high advisory is a
new issue, not a reopening of this one.

**Spec feedback.** `WF-06` has no rule for an advisory with no patched version;
the exception mechanism and its owner-only renewal belong in the spec. See the
"spec: WF-06" Backlog issue. Related IDs: SEC-07, SEC-14, WF-06, OPS-06.

## 2026-11-21 — v0.32.0 — issue #720 (design_system locale source on kernel update)

**What happened.** The v0.32.0 release pull request's N-1 update proof failed
at `Contracts: i18n`: `engines/design_system/app/frontend/locales/en.json is
stale`. The fixture requested `design_system/app/frontend`, so the new
generated locale JSON arrived, but the old `design_system/config/locales`
source did not. v0.32.0 added the `pagination.page_of` key, so regenerating
from the old source produced the old JSON.

**What changed.** The adoption fixture requests both
`design_system/app/frontend` and `design_system/config/locales` on both updater
passes. `kernel_update` still updates design_system only per requested folder;
the fixture now requests the source of the generated files it wants.

**Reading.** GEN-07 says design_system is updated folder by folder on request.
A generated folder and the catalog it is generated from stay consistent only
when both are requested; the fixture follows that reading rather than widening
`kernel_update`'s default paths.

**Spec feedback.** GEN-07 could say that requesting a generated folder also
requires its source catalog. Related IDs: GEN-07, CT-08.

## 2026-11-21 — v0.33.0 — issue #642 (chart option ownership)

**What happened.** The chart slice replaced the raw server option with a typed
`{ series: [...] }` DTO and built the ECharts option in `@design_system/chart`.
FE-08 says features pass an option object built by a pure function that lives
next to the feature component.

**Reading.** The issue #642 outcome allows "a typed chart prop (or a narrow
server-side DTO)". The wrapper keeping ECharts details, theme, states, and
formatters in one place is the tighter reading; a feature builder would repeat
that logic and expose ECharts types outside design_system. The typed DTO stays.

**Spec feedback.** Filed as "spec: FE-08 feature-side chart option builder"
(#731) so the owner can choose between the feature-side builder and the
wrapper-owned builder. Related IDs: FE-08, FE-11, FE-16, FE-20.

## 2026-11-23 — supervisor harness — owner request

**What happened.** The supervisor paused twice on its own
(`2026-11-22T15:25Z` and `2026-11-23T05:42Z`) while v0.37.0 was still moving.
The second pause left only the v0.37.0 audit tracker open. Separately, the
issue list grew by 52 items in two days because every protocol finding and
audit result was filed as its own future-milestone issue.

**Root cause.** The harness had four independent faults: the stop detector
matched `OWNER DECISION NEEDED` anywhere in the run output (including a
process listing that contained the prompt) and treated a three-hour timeout as
an owner decision; the no-progress counter watched only GitHub counts (capped
at 100 issues) and ignored local work; the cron environment did not contain
`opencode`, Ruby, or the mise shims; and the flock file descriptor was
inherited by `timeout`/`opencode`, so a surviving child could block the next
supervisor. State, including `NEEDS_OWNER` and the issue-freeze policy, lived
in `/tmp`, so a reboot could silently discard an owner decision. The planning
rule in the protocol was read as "file every finding for every future
milestone now", which front-loaded the whole round.

**What changed.** The harness now exports the tool PATH, keeps state under
`${XDG_STATE_HOME:-$HOME/.local/state}/rafelo-supervisor`, compares a hash of
GitHub counts plus the local worktree, treats GitHub failures and model
failures as retryable infrastructure events with backoff and a distinct
reason, accepts only a standalone final-line marker (ANSI-stripped) or the
`RAFELO_OWNER_DECISION_FILE` sentinel, closes the lock FD for child commands,
checkpoints a dirty worktree before the next run, stops the session
deterministically, and gives the final audit timeouts and a `main` branch
check. The hourly report reads the lowest open version milestone and flags a
run older than seven hours. The issue list is frozen to the existing
trackers; the supervisor plans only the current and next milestone.

**Spec feedback.** §9 requires the trials with the AI's own GitHub identity
while §11 makes the owner hands-off and §10 classifies the identity as
person-only; the final audit also requires zero open `priority: high` issues
while #535 (no patched picomatch) and #364 (a repository secret) need the
owner. §4 should say that only the current and next milestone are planned,
not every future milestone. §9 should define the trial freeze point because
the final milestone changes AI files and generators. The adoption proof now
runs on the release pull request and nightly, so the spec text should name
that trigger. Related IDs: WF-02, WF-03, GEN-07; process sections 2, 4, 9.

## 2026-11-23 — v0.37.0 — issue #788 (the removed N-1 generated-page leg)

**What happened.** #761 parked the N-1 generated-page leg behind a version
condition while the generator's output failed the frontend guards (#661).
#782 removed the whole leg, generator calls included, and its pull request
said the #661 workaround was no longer needed. The version condition was the
workaround; the leg was the proof that an adopted app's generated module and
page survive a kernel update (GEN-02, GEN-07). Its spec was rewritten to assert
that the script no longer mentions `legacy_check`, so the guard's own test
locked the removal in.

**Root cause.** A feature pull request may edit `script/ci/` like any other
file. The diff looked like cleanup of a workaround, the release still passed
because nothing else checked that `run_update` generated code, and the test
change made the loss look intentional. A guard leg removed inside a feature
pull request is a guard change; protocol §11 puts it in the person-only bucket,
which would have stopped it before merge.

**What changed.** `script/ci/adoption` generates the module and the page with
the N-1 generator before `bin/kernel_update`, adds the slice's keys to the
app-owned `config/grants.json`, runs setup unfrozen, and gates the updated app.
`spec/template/adoption_script_spec.rb` now asserts the generation calls exist
and run before the update, so deleting or re-parking the leg fails a test.
Changing `script/ci/` from a feature pull request is called out in the pull
request body as a guard change.

**Spec feedback.** None; the protocol already covers it. Related IDs: GEN-02,
GEN-07, TS-07; protocol §11 points 1 and 3.

## 2026-11-24 — supervisor cron isolation — owner request

**What happened.** The supervisor keepalive cron disappeared twice
(2026-11-23 and 2026-11-24) while the tmux session stayed alive. Each time a
test or maintenance command was run with a temporary `SUPERVISOR_STATE`; the
old `stop.sh` and `install.sh` removed every `# rafelo-supervisor` line and
used the fixed `rafelo-supervisor` session/title, so they removed or killed
the real supervisor's entries. The report cron survived because it uses a
different marker.

**Root cause.** Cron and tmux identity were global, not derived from the
state. A temporary state had no isolated identity.

**What changed.** `docs/development/supervisor/state.sh` derives the default
state, a per-state session, and a per-state title. `stop.sh`, `install.sh`,
`ensure.sh`, `report.sh`, `supervisor.sh`, and `final_audit.sh` source it.
Cron filtering removes only the target state's lines; a line without
`SUPERVISOR_STATE` belongs to the default state. The report cron runs
`ensure.sh` as an hourly keepalive and refuses to post for a non-default state
without an explicit `RAFELO_REPORT_ISSUE`. The canary now covers a temporary
`stop.sh` leaving the default cron intact (53 cases).

**Spec feedback.** This is repository tooling, not a rule change. The
observable lesson is that every test hook must use the same state/session/title
boundary as production; a fixed global name is not a boundary.

## 2026-11-24 — v0.42.0 — issue #684 (final skills audit)

**What happened.** The final skills audit read the nine shipped project skills
(`add-copy`, `add-design-system-component`, `add-module`, `add-read-page`,
`add-write-action`, `deliver-request`, `expose-public-interface`,
`fix-failing-guard`, `migrate-a-feature`) and all 49 pinned `oo-*` pack skills,
then checked every path, command, generator, rule ID, and layer-to-skill row
against the code. It found nine S2 drift items across five task skills, one
adjacent S2 in the root guide and `deliver-request`, and thirteen S3 items. The
pack itself was not edited.

**Root cause.** The task skills were written before the page generator settled
its engine-spec, fixture, and generated-contract paths, and before the later
CI and AI-file changes. They still described a hand-edited contract folder, an
app-level request spec, an `<upstream>` fixture folder, and a Ruby form that
uses `issues()`. `add-module` also carried the pre-GEN-05 split between product
modules and domain engines.

**What changed.** `add-read-page` and `add-write-action` now name the engine
request spec, the resource-named upstream fixture folder, and the page schema
plus `npm run contracts:generate` instead of a hand-edited contract. The
write skill distinguishes the Ruby form's ActiveModel `valid?`/`errors` from
the frontend `forms/` model's `issues()`. `add-design-system-component` points
at the catalog container and lists the TS-11 baseline for a person's review.
`add-module` follows GEN-05: both kinds keep errors, ratchets, contracts,
migrations, specs, and e2e; only a product module gets routes, registry,
permissions, budgets, and navigation. `migrate-a-feature` creates the engine
before the page, moves the schema rather than the generated JSON, and separates
a ratchet count fall from removing a lint exemption. `add-copy`,
`expose-public-interface`, `fix-failing-guard`, and `deliver-request` received
the audit's wording and map corrections. The root guide adds the own-identity
bullet (WF-03), the local-transaction qualifier from this file, and the
`oo-working-with-legacy-code` map row; the same row is in `ai-files.md` and
`14_working_with_ai.md`. `docs/opencode.md` counts the pack separately and no
longer says the version lives in `AGENTS.md`.

**Remaining, not blocking this audit.** #904 (the unlisted-skill check exempts
every `oo-*` name rather than only the pinned pack) and #818 (the conflict
checker does not require a rule and resolution per row) are guard changes; a
person approves them. The 16 pack-versus-project conflict rows still match the
pinned pack and no new conflict was found.

**Spec feedback.** None new; the audit confirms the shipped skill count and
the layer-to-skill map. Related IDs: CT-09; TS-07; GEN-02; GEN-05; BE-13;
TS-11; WF-03; 14.

## 2026-11-26 — v0.43.0 — issue #953 (metrics endpoint exposure)

**What happened.** `/core/metrics` answered any caller that could reach the
app, with only a per-IP throttle, and its series are process-local. OPS-04 is
a review row, so the spec never said who may scrape the endpoint or where the
per-process series are aggregated.

**Root cause.** The endpoint was added as part of OPS-04's instrumentation
without an exposure rule. A scrape endpoint reads like an internal service,
but nothing stopped the public edge from reaching it.

**What changed.** `Rafelo::Core::InternalNetwork` accepts loopback, private,
and link-local addresses (IPv4-mapped IPv6 unwrapped); `MetricsController`
answers `404` to every other caller before rendering, keeps its throttle, and
relies on `ActionDispatch::RemoteIp` so a forged `X-Forwarded-For` from an
untrusted peer does not grant access; a forwarded address that does not
resolve to a client (a malformed value leaves the peer) also fails closed, and
`internal?` accepts addresses only, never a CIDR. OPS-04 now states the rule and that the
scrape backend aggregates the series; the app adds no second store.

**Spec feedback.** Should OPS-04 name the endpoint, the allowed exposure (a
private network or a service token), and the aggregation point? The current
reading is recorded in the "spec: OPS-04 metrics endpoint exposure" question.
Related IDs: OPS-04, SEC-13, BE-12.

## 2026-11-26 — v0.43.0 — issue #970 (upstream connection pool)

**What happened.** `UpstreamClient` built its Faraday connection in the
client, so persistent connections were reused only inside one gateway's calls
and every request opened a new TCP/TLS connection. BE-05's persistent-
connection bullet is a SHOULD, and #874's answer left sharing the pool or
retyping the bullet to the owner.

**Root cause.** The client owned the connection because it is built per
request, and nothing above it owned a process-wide pool.

**What changed.** `Rafelo::Core::UpstreamConnectionPool` keeps one bounded
pool per named upstream for the process. A call borrows a connection for that
call and returns it afterwards, and a download holds it for the stream; the
just-returned connection is handed out first, so a client's sequential calls
reuse one socket. The size is the
smaller of the process capacity (Puma threads, the executor's calls, and the
download streams, all from typed configuration, BE-21) and
`max_concurrent_calls`, BE-05's upper bound; the pool spec records it. A
borrower that finds no free connection waits only until the request deadline
and then fails as `upstream.timeout` (BE-16); an earlier `min(puma_threads,
bulkhead)` was smaller than the bulkhead and could time out a healthy
upstream. The borrow runs outside the circuit breaker, so a local pool
shortage is not recorded as an upstream failure and cannot open the circuit
for a healthy upstream.

**Spec feedback.** None new; #874's owner answer covers the SHOULD and this
implements it. Related IDs: BE-05, BE-16, BE-21.

## 2026-11-26 — v0.43.0 — issue #1032 (download queue deadline)

**What happened.** The download producer pushed chunks into a bounded queue
with a blocking push. A slow client stopped the consumer inside
`stream.write`; the queue filled and the producer kept a pooled upstream
connection borrowed past the request deadline.

**Root cause.** The queue handoff had no deadline, so the producer's only
bound was the consumer's pace, which the client controls.

**What changed.** The producer's push and the consumer's pop both wait at most
the request deadline and fail as `upstream.timeout`; the producer's error
handoff is best effort because the consumer's own bounded pop reports the same
timeout. A controller spec stalls the consumer and asserts the source
unwinds at the deadline with `upstream.timeout`, which releases the pooled
connection. The producer throws out of the upstream call at the deadline, so
the client's breaker records no outcome at all: a `skipped_errors` entry is
recorded by Stoplight as a success and resets the failure streak, which could
close a half-open circuit without a successful response. The controller then
raises `DownloadStalled` (same `upstream.timeout` code) to the consumer; the
upstream error metric (`rafelo_upstream_errors_total`) does not count it, while
`rafelo_upstream_calls_total` and the request's own error record still do. A
viewer's pace is a local condition, not an upstream failure (the #1058 reading
applied to the queue), so five stalled viewers cannot open a healthy upstream's
circuit. The other path is a silent upstream: the consumer's own wait for the
first chunk times out on the controller thread, the controller kills the
producer, and the interrupted call records no outcome either. Controller specs
drive a real client with a slow consumer and with no first byte; download specs
also stall between two failures and as a half-open probe and assert the circuit
state.

**Spec feedback.** None new; BE-18 already aborts a stream whose deadline
passes. Related IDs: BE-05, BE-16, BE-18.

## 2026-11-28 — round 3 — issues #1202 and #1250 (non-converging gates)

**What happened.**
- Round 3 was meant to clear the Backlog. In about 27 hours it closed 13 of
  the 124 issues open at the restart, while the gates filed 26 new S3
  findings.
- In v0.45.0, `apply_check` was patched about eight times, each time for a
  neighbouring CSS edge case: an escaped `url()`, a CRLF after a hex escape,
  a form feed, an overlapping `*/`.
- In v0.46.0, five low-priority issues produced thirteen S2 findings in
  `deploy_preflight`.

**Root cause.** Four factors worked together.
- The gate audit had no admission rule. The protocol did not define S1, S2
  or S3, did not ask for a failure scenario, and did not state whom a guard
  defends against. Every edge case an auditor could imagine became work.
- The findings clustered in hand-written parsers for small languages: CSS
  comments, CODEOWNERS globs, dotenv-style secrets files. Their input space is
  unbounded, so an unbounded audit never runs out of cases.
- Each fix patched the reported string instead of the input class, so the
  next audit found the neighbouring case. The selector check stopped drawing
  findings only once it switched to the TypeScript AST (#1139).
- The work is recursive: guards check code, canaries check guards, and audits
  check canaries. Every layer is a new surface for findings.

**What changed.**
- #1203 scoped round 3 to the issues open at the restart.
- #1250 added finding admission to protocol section 5:
  - every finding states a failure scenario;
  - severity follows impact;
  - the threat model depends on the surface;
  - fixes cover the input class;
  - a second same-class finding replaces a hand-written parser;
  - three rounds of findings on one component force a redesign.
- Production runtime code keeps the full adversarial threat model. Only CI
  tooling is judged against honest mistakes and shortcuts.

**What "good enough" means here.** Quality is the absence of failures that
someone will actually hit, weighted by harm. It is not the absence of
findings. The S1/S2 rules are unchanged, and pre-existing S1/S2 gaps are
still fixed.

**Spec feedback.** None. Finding admission is a process rule, so it lives in
the protocol, not in the specification.

## 2026-11-30 — v0.53.0 gate — issues #1392, #1393, #1398

**What happened.** The v0.53.0 gate audit found three S2s in the release
candidate. `DataTable`'s new `caption` was required in one release, so an
adopter's existing call failed `tsc` after `bin/kernel_update`.
`chartPointSchema.date` narrowed from any string to a date-only value in one
release, so a timestamp an adopter's props object emitted made
`pageSchema.parse` throw at the page boundary. `TabsProps.selectedKey`
advertised `string | null`, but the pinned React Aria cannot represent a
controlled empty selection; `null` made the component uncontrolled and
rendered the first tab.

**Root cause.** Each change was correct in isolation but shipped the public
surface change in one step. The in-repo caller was updated in the same pull
request, so the template's own gate could not see the adopter break. #746
recorded the React Aria limitation, but the public type still promised the
unsupported form.

**What changed.**
- `caption?: string` for v0.53.0; the catalog passes it and the table keeps
  its accessible name; #1395 makes it required in a later release (ARCH-05,
  FE-21).
- `chartPointSchema.date` accepts `z.iso.date()` and
  `z.iso.datetime({ offset: true })` for v0.53.0; the chart formats a
  date-only point in UTC and a timestamp in the app zone; #1396 tightens to
  date-only with `!` (CT-02, CT-05, CT-12, FE-20).
- `TabsProps.selectedKey` is `string | undefined`; the runtime `null`
  fallback stays so a JavaScript caller cannot hit the #746 loop; #1413
  restores null support when a stable React Aria supports it (FE-07).
- The reading of CT-02 versus CT-12 is recorded in #1414: the old schema was
  too loose, but the additive bridge is used because the observable contract
  changed for a value an adopter could have sent.

**Spec feedback.** #1414 asks whether a schema that accepted a
non-conforming value should always take the two-release bridge or may enforce
the existing rule immediately. Related IDs: CT-02, CT-05, CT-12.

## 2026-11-30 — v0.54.0 — #837

**What happened.** OPS-04 was a SHOULD with no dashboard or alert target and
no checkout-wait history. #837 asked for the definitions and the pool-wait
series.

**Reading.** #886 answered that the template does not ship a monitoring
service and that OPS-04 makes no series mandatory. This change therefore
ships starter definitions the adopter loads into their own Prometheus and
Grafana (`config/monitoring/`), documents them in
`docs/operations/monitoring.md`, and leaves the service to the adopter. The
upstream checkout wait is one histogram, not a total plus a sum, because the
totals had not shipped in a release and the histogram answers both "how
often" and "how long"; the database checkout wait is measured around
ActiveRecord's public `ConnectionPool#checkout`, so a checkout that blocked
on an exhausted pool lands in the upper buckets. The stated p95 target is
500 ms at the request boundary over ten minutes.

**Spec feedback.** None: #886 already asked where dashboards and alerts live,
and the answer places them in the adopter's monitoring service. Related IDs:
OPS-04, BE-21, SEC-08, ARCH-13.

## 2026-11-30 — v0.54.0 gate — #1418

**What happened.** The two independent audits and the gate review found four S2s
in the v0.54.0 candidate: the new `downloads.max_concurrent` was a hard
requirement on the app-owned `config/core.yml` (#1426); the database pool's
Puma term came from that file while Puma reads `RAILS_MAX_THREADS` (#1427);
`RestorePreparation` dropped the `url:` keyword that the app-owned restore task
still used (#1428); and `ScratchTarget.for_test` was a public production bypass
of the live-target and role checks (#1429). Each has its own fix PR; the S3s are
#1431-#1442 and #1444.

**Reading.** An app-owned config key added by a kernel release defaults to the
previous behavior (`Rafelo::Core::Downloads`, the `Csp` precedent). A typed
value that a framework also reads must name the framework's source: the
database pool's Puma term follows `RAILS_MAX_THREADS` (Puma's source), and
`core.yml` `puma_threads` stays the upstream connection pool's allowance;
#1445 asks the spec to name one source. The restore URL keyword stays for one
release as a bridge (#1444 removes it). The test factory is test-only.

**Spec feedback.** #1445. Related IDs: BE-08, BE-21, OPS-07, SEC-16, ARCH-09.

## 2026-12-01 — v0.56.0 — #1505

**What happened.** The built-URL guard drew findings in three consecutive fix
rounds (rounds 1, 2 and 3/3b): each round added a selector for the form the
last audit named, and the next form was still open, while the growing selector
set also rejected same-origin template bases. Protocol section 5's loop
detection applies to the component.

**Root cause.** A `no-restricted-syntax` selector matches one AST shape instead
of evaluating what the expression is worth. The guard's rule is about the
static value of a URL argument, not about the shape that produced it.

**What changed.** `rafelo/no-built-url` in `script/ci/eslint/rafelo.mjs`
replaces the `urlBuilding` and `urlCalls` selector groups with one evaluator
(literals, no-expression templates, casts, static concatenations, leading
quasis, conditional and logical alternatives). It reports a fetch argument, a
`new URL` first argument, or a JSX `href`/`src`/`action`/`formAction`/`poster`
whose static value is an app path or an absolute URL, and a `new URL` base with
an absolute origin; it keeps the exact `/core/client_errors` fetch. The
05_frontend.md form (a template or concatenation that starts with an app path)
stays reported anywhere else. Same-origin template bases (`/${locale}/`,
`${origin}/`) and every relative fetch form (literal, concatenation, cast) are
now consistent. The static boundary is explicit: a literal held in a variable
and read later (`const d = "/orders"; fetch(d)`) and a URL assembled by a
function stay legal; that is #1490, and #1500's ordinary expression forms are
evaluated where they are static.

**Spec feedback.** 05_frontend.md (line ~918) and 07_testing.md name the
`urlBuilding` selector as the mechanism. The rule and its canary classes are
unchanged, but the mechanism is now an evaluated local rule; #1508 asks the
spec to name the rule instead. Related IDs: FE-18, ARCH-10, TS-07.

## 2026-12-02 — v0.59.0 — #1050

**What happened.** The CT-01 parity check compared the shared keys and the
`app`, `auth`, and `trace` identifiers, but not the `nav` item keys, the
`errors` record value, or any type cell.

**Root cause.** The check only walked object properties and only one level of
three named scopes; it never read the table's Type column.

**What changed.** `checkEnvelopeTable` now compares every known row's type
cell (the shared schema's type and the table's own page types), walks `nav`
items, and requires the `errors` row to name its message value. The CT-01
table names all five nav item keys (`key`, `label`, `path`, `icon`, `current`),
matching `sharedPropsSchema` and ARCH-06.

**Spec feedback.** #1633 asks the spec to confirm the nav row wording.
Related IDs: CT-01, CT-09.

## 2026-12-02 — v0.59.0 gate — #1637, #1638

**What happened.** The extended CT-01 parity check's first release rejected
valid table prose and coupled its canary mutations to the app-owned CT-01 doc.

**Root cause.** The mutation cases rewrote exact phrases from
`docs/architecture/04_contracts.md`, which `script/ci/kernel_update` keeps when
an adopter customized it, so the kernel's cases failed on a valid reworded
copy. The parser also treated every backticked token as a claimed key and every
Type cell as an exact string.

**What changed.** The mutation cases run on a self-contained canonical table;
the real doc is still checked unchanged. `true`, `false`, and `camelCase` are
prose, not keys; a row splits on unescaped pipes and `\|` normalizes to "or"; a
trailing Type-cell parenthetical is ignored; the `errors` row may name its
value as `message` or by its type word `string`. The missing-key and
unknown-key directions stay, so a typo in a shared key or in `app`, `auth`,
`trace`, or `nav` still fails; page-key completeness and duplicate rows are
#1641. Every identifier-shaped backticked token in a scoped Purpose cell is a
key claim; the prose set is a fixed vocabulary (the JSON type words plus
`true`, `false`, and `camelCase`), and the shipped table uses `null`.

**Spec feedback.** #1640 asks CT-09 to name the extended check, the prose
convention, and the errors wording. Related IDs: CT-01, CT-09, GEN-07.

## 2026-12-02 — v0.60.0 — #1042

**What happened.** `@babel/core` moved to 8.1.2 after the 00_README held-back
row was removed, but no Renovate rule recorded whether the hold was dropped
on purpose. The spec excerpt still names 7.29.13.

**Root cause.** The hold was a table row without a matching Renovate rule, so a
major upgrade could land without the decision that the row represented.

**What changed.** React Compiler through `@rolldown/plugin-babel` builds and
passes `bin/ci` on Babel 8.1.2, and the render-count test
`engines/core/app/frontend/lib/react_compiler.test.tsx` passes with the same
plugins. `renovate.json` now records Babel 8 as accepted and holds the next
major with `allowedVersions: "<9.0.0"`; the generated held-back table names
the pinned 8.1.2.

**Spec feedback.** The 00_README package excerpt still shows `@babel/core`
7.29.13 while the accepted pin is 8.1.2. #1654 asks the owner to update the
excerpt. Related IDs: WF-06, FE-10.

## 2026-12-03 — v0.61.0 gate — #1718, #1719

**What happened.** The TS-04 role-query name guard drew findings in three
consecutive rounds after #740: #1707 (a hoisted literal), #1719 (a valid
parameter was reported), and #1718 (any call expression was accepted). The
loop count for this component is three rounds; the owner stopped the patching
in #1693 on 2026-12-03 and directed one positive rule.

**Root cause.** Each round extended a negative matcher (literal, then hoisted
literal, then call handling) and the next form was still open. The ESLint rule
and `script/ci/test_selectors` also grew separate scope and literal logic.

**What changed.** Both guards now accept one form: the `name` value is a
direct call to the shared `i18nName` helper imported from a `test_i18n`
module. The app helper is `@/lib/test_i18n`; an engine test uses its own
`test_i18n` module because ARCH-04 forbids an engine importing `app/`. A
parameter, member, conditional, template, identifier, local wrapper, or
chained call fails. One bad canary per form; a legal import and a namespace
import prove the positive path. Tests that selected by a dynamic value use a
stable test id instead, and the component tests call `i18nName` at the query.

**Spec feedback.** The owner's #1693 comment is the exact wording; no new
question is needed. Related IDs: TS-04, TS-07, FE-09.

## 2026-12-03 — v0.63.0 — #718

**What happened.** v0.62.0 kept the dead `meta.csrfToken` in the sign-in page
contract for one release so an adopted schema that still required it kept
parsing. v0.63.0 is the removal release: the sign-in page never read the token,
and the session form submits with the request's own authenticity token.

**Root cause.** The sign-in page moved to Inertia `useForm`, which submits the
form with the request token; the page-local `csrfToken` prop became dead
surface, but removing it in the same release would have broken adopted page
schemas (CT-05/CT-12).

**What changed.** Removed `meta.csrfToken` from the sign-in page schema, the
server props, and the generated page contract. Migration note for adopters
updating to v0.63.0: delete any `meta.csrfToken` field from a copied sign-in
page schema or test fixture; the sign-in page submits with the request token
and no longer accepts or requires the prop. The generated contract now has an
empty `meta` object.

**Spec feedback.** None; this is the second release of the additive-first
CT-05/CT-12 change tracked by #718.

## 2026-12-03 — v0.63.0 — #340

**What happened.** The v0.19.0 gate notes asked whether the PostgreSQL pin check
was split, whether the credentials canary covered a path mismatch, whether
`AuditPartitions` should split, whether `restore_drill` required
production-style inputs, how the template's committed production credentials
are handled, and where to record that the v0.19.0 gate fixes landed as commits
in the gate PR.

**Root cause.** The pin checks live where their inputs live: `pins` reads the
Dev Container compose file, while `deploy_preflight` reads `config/deploy.yml`
and compares its accessory major with the Dev Container. The credentials
canary already covers both a missing and an extra production path. The restore
drill defaulted to the test environment and made the role check optional, so a
drill could pass against the wrong role.

**What changed.** The split is documented in both scripts; the deploy accessory
check stays in `deploy_preflight` because it owns `config/deploy.yml`.
`restore_drill` now refuses to run without `RAILS_ENV` and
`RESTORE_EXPECTED_ROLE`, and a spec proves both refusals. `AuditPartitions`
stays one class at 133 lines because it still owns one lifecycle; split the
DDL, grants, and retention when it grows. The template generator already
writes an empty `production.yml.enc` with a fresh key, so the committed
template file is never the adopter's production file. The v0.19.0 gate fixes
landed as commits in one gate PR rather than one PR per finding; that
deviation is recorded here for the next gate.

**Spec feedback.** None. Related IDs: OPS-06, OPS-07, OPS-08, SEC-16.

## 2026-12-04 — v0.64.0 — final audit (#1765)

**What happened.** The post-release skills audit on v0.63.0 found three S2
AI-file drifts: `migrate-a-feature` sent a page slice into a domain engine, the
always-on conflict row called a gateway a public surface, and the layer maps
routed props objects, gateways, Ruby forms and controllers to `oo-ruby`. The
three fixes (#1766, #1768, #1770) and the two critical `image_processing`
advisories (#1772) moved the release candidate to v0.64.0. The v0.64.0 gate
reran every canary, the independent audit and the eight workflow trials on the
release (round 6), then completed the final audit.

**Root cause.** The task skills, the root guide and `ai-files.md` were written
and corrected in different rounds. When the engine-kind rule or the pack's
scope settled, only the copy the audit named was fixed, so the same layer map
survived in another file. The post-release audit found the drift only because
the skills audit ran after the tag, not before it.

**What changed.** `migrate-a-feature` now branches on the engine kind: a
product module gets `rafelo:page`, a domain engine moves a public concept and
never gets routes or pages. The always-on row and its lessons-learned copy name
the owning engine's public object and state that a gateway is private; the
spec copy is #1767. `AGENTS.md`, `ai-files.md` and the five task skills send
props objects, gateways, Ruby forms, controllers, components and hooks to
`oo-working-within-a-framework`, and keep `oo-ruby` for plain value objects;
the spec copy is #1769. `image_processing` 2.2.2 with `ruby-vips` 2.3.0
(`require: false`) closes GHSA-jm85-wxjw-3vv5 and GHSA-v99p-m5vm-fqqc while
keeping Active Storage's vips variants. The final audit filed one S3: the
SEC-07 traceability row still named the removed #535 exception (#1774).

**What the trials proved.** The eight round-6 trials ran on v0.64.0 in a fresh
adoption (`round-6` in `yutna/rafelo-trials`) and all passed; trial 8 is the
open draft plan for a person. The `guard_approval` failures in trials 3 and 4
are the single-owner `CODEOWNERS` limit recorded in those trials, not guard
edits; trial 6 needed one mechanical hand-over for a duplicate CI run.

**Spec feedback.** None new in the shipped AI files. The owner-only copies keep
the old gateway wording (`01_architecture.md:648`, #1767) and the old layer map
(`14_working_with_ai.md:219`, #1769). Related IDs: 14 (ADR-32), GEN-01,
GEN-02, GEN-05, ARCH-04, ARCH-05, ARCH-08, ARCH-09, OOP-01/02/07, SEC-07,
WF-06, OPS-06.

## 2026-12-05 — v0.66.0 gate — issue #1812

**What happened.** The v0.66.0 gate audit found that the deploy preflight read
`config/deploy.yml` with `YAML.safe_load_file` and never rendered it as ERB, as
Kamal does. A valid `asset_path: <%= ... %>` was rejected, and a
`secrets_path: <%= "config/app" %>` was compared as its literal template text,
so a tracked `config/app` holding `RAILS_MASTER_KEY` passed the tracked-secret
check. The destination overlay was also applied only to `secrets_path`, not to
the other checked keys.

**Root cause.** The preflight kept a hand-written config reader beside Kamal's
own `ERB` + YAML + overlay loader. The first gate that exercised the
documented ERB form found the same class as the hand-written parsers section 5
names: the tool's own input form was not the one the guard read.

**What changed.** `script/ci/deploy_preflight` now renders each profile file
and its destination overlay through `ERB` with Kamal's `trim_mode: "-"`
before `YAML.safe_load`, caches the merged profile, and checks the effective
values. An ERB error is a preflight message that names the file and the
exception class, never a backtrace or a line. Canaries pin ERB values, an ERB
error, a tracked secret under an ERB `secrets_path`, and an overlay that
changes `env.secret`; the tracked-secret case fails on the pre-fix script.
`09_enforcement.md`, `13_operations.md` and `docs/deployment.md` state the
rendering and overlay behaviour.

**Spec feedback.** The OPS-06 text described the overlay only for
`secrets_path`; this change reads it as the effective profile for every check,
which tightens the guard and matches Kamal. Related IDs: OPS-06, SEC-07, TS-07.

## 2026-12-05 — v0.66.0 gate — issue #1814

**What happened.** PR #1808 added custom-example coverage but changed the
default path's example check from "must exist and name `RAILS_MASTER_KEY`" to
"check it when present". A deleted `.kamal/secrets.example` then passed,
except the accessory error that masks it in this repository. The spec-owner
monitor found the loosening during the v0.66.0 gate.

**Root cause.** The new `example_paths` kept only existing files, and the spec
copies were rewritten to match; no canary covered a missing default example.

**What changed.** The default path requires `.kamal/secrets.example` again; a
custom `<secrets_path>.example` stays "when present", and the default example
beside a custom path is checked when it exists. `09_enforcement.md`,
`13_operations.md` and `docs/deployment.md` restore the wording. A missing
default example canary fails on the pre-fix script.

**Spec feedback.** None. Related IDs: OPS-06, SEC-07, TS-07.

## 2026-12-05 — v0.66.0 gate — issue #1821

**What happened.** The gate audit found `.env.ci.production` read by a bare
line split: an indented comment, a whitespace-only line, or `export
KEY=value` became a key, so `env.clear is missing ...` blocked a valid
profile. The same reader was duplicated in `script/ci/production_routes` and
`spec/config/deployment_spec.rb`.

**Root cause.** Hand-written copies of the shell/dotenv grammar grew beside
the Dotenv parser the secrets files already use.

**What changed.** `script/ci/env_file.rb` is the one `EnvFile` parser
(substitutions disabled) used by the preflight, `production_routes`, the
deployment spec and the production boot spec; the preflight's secrets parser
uses it too. Canaries cover
indented comments, blank lines, `export` and a malformed line.
`09_enforcement.md`, `13_operations.md` and `docs/deployment.md` state the
grammar.

**Spec feedback.** None. Related IDs: OPS-06, SEC-07, TS-07.

## 2026-12-05 — v0.69.0 gate — issue #1877

**What happened.** The v0.69.0 gate audit found `cache_keys` rejecting a valid
restore key spelled `./Gemfile.lock` (F-02), and the v0.68.0 and v0.69.0 gates
both drew cache-expression findings. Section 5's loop rule applied.

**Root cause.** The script read each `${{ }}` expression as a bag of primaries,
not as a grammar: operators, grouping, truthiness, env levels, and function
return types were each a separate hand-written shape, so every fix moved the
defect to the next shape.

**What changed.** `script/ci/cache_keys` parses the documented GitHub Actions
expression grammar into an AST (precedence, unary, comparisons, `&&`/`||`,
parentheses, calls, indexes) and evaluates it with GitHub's value rules. A
boolean-returning function does not carry a hash; `hashFiles()` calls are
compared as whole argument sets; hash paths are normalized (`./`,
`config/../`); `matrix.os` counts only when the job declares it; env values
resolve in the scope they are defined and may use only that scope's contexts
and functions (workflow: `github`, `secrets`, `inputs`, `vars`; job adds
`needs`, `strategy`, `matrix`; step adds `env`, `runner`, `hashFiles`); restore
keys must carry the key's hash and OS in the same order. The canary grew from
59 to 84 cases, one class per case. The 59 old cases passed the #1891
redesign; five of them asserted workflow/job env values that actionlint
rejects and were moved to the step scope by #1901.

**Spec feedback.** Filed #1890 (`spec: TS-09 define the restore-key hash call
and order rule`) for the reading the text does not state. Related IDs: WF-07,
TS-09, TS-07, OPS-09.

## 2026-12-05 — v0.69.0 gate — issue #1892

**What happened.** The round-2 audit added a template-literal `readFileSync`
and a new local rule file to the lint configuration; the lint cache input spec
stayed green because its regex matched only one read shape.

**Root cause.** The spec repeated the hand-written matcher the section 5 loop
rule names: it read one production of the rule source instead of the rule
source's grammar.

**What changed.** `spec/support/lint_cache_inputs.mjs` parses
`eslint.config.mjs` and the local modules it imports with `espree`, resolves
every identifier through `eslint-scope` (so an aliased `readFileSync`, an
aliased `path.join`, a local `const` or destructured binding of either, and two
same-named consts in different scopes each resolve to their own declaration),
collects `new URL` string and template-literal reads, and fails closed on a
shape it cannot resolve. The spec requires every
resolved path in all six `LINT_HASH` copies; a new imported rule file now
fails the real spec. The first version used a flat last-wins const map and a
name-only callee match; the round-3 audit found that shadowed and aliased
reads escaped, so binding resolution is the redesign the loop rule required.
The spec has 19 examples.

**Spec feedback.** None. Related IDs: WF-07, TS-09, TS-07, TS-05.

## 2026-12-06 — v0.71.0 gate — issue #1969

**What happened.** An adopter whose organization replaced the template's
`@OWNER` with a team, such as `@acme/team`, could not approve any guard change.
`guard_approval` told the pull request to list a user login, but the check reads
the merge base's CODEOWNERS, so the pull request that added one was rejected
too. The only way through was to disable or bypass the check.

**Root cause.** The message named the state the checker needed but not who
could reach it, and the adoption step said to assign CODEOWNERS without saying
that a guard path needs a user login. The checker cannot resolve a team or an
email to a review login with the token the pull request workflow has.

**What changed.** The message now says the pull request cannot repair itself:
an administrator adds the user login on the base branch outside the check
(WF-03 adoption bootstrap), then the pull request updates onto that base.
`00_README.md`, `09_enforcement.md` and `11_workflow.md` state the same.
`guard_approval_canary` has 61 cases, including a team-only base where the head
adds a user login and receives that user's approval, and still fails.

**Spec feedback.** None. Related IDs: WF-03.

## 2026-12-06 — v0.72.0 gate — issue #1993

**What happened.** The v0.72.0 gate audit found R4-01 (S1): the TS-04 selector
guard missed Playwright's deprecated selector-taking methods. `page.click('.x')`,
`page.$('.x')`, `page.fill('#x', …)` and `page.waitForSelector('.x')` passed
`test_selectors` and ESLint. The previous gate had already drawn a finding on
`test_selectors`, so section 5's loop rule applied.

**Root cause.** The script kept a hand-written deny-list of Playwright methods
(`locator`, `querySelector`, the text helpers); every method outside that list
was invisible. The second gate reached another member of the same class.

**What changed.** `script/ci/test_selectors.mjs` reads the installed
`playwright-core` declarations and takes every `Page`/`Frame` method whose first
parameter is `selector`, plus `dragAndDrop(source, target)`; calls on the
`page`/`frame` fixtures are findings. `locator`, `frameLocator` and
`dragAndDrop` are findings on a locator chain too. `getByRole`/`getByTestId`
chains and page navigation remain legal. The canary grew from 13 to 23 cases,
one per method and one per safe chain; the repository scan is 63 files, 0
findings. The guard fails closed when the Playwright declarations are missing.

**Spec feedback.** None. Related IDs: TS-04, TS-07.

## 2026-12-06 — v0.72.0 gate — issue #1994

**What happened.** The v0.72.0 gate audit found R4-02 (S2): the template's
`@OWNER` placeholder parses as a user login, so a fresh adopter's first guard
pull request was rejected with the generic "without an approval" message. The
team/email bootstrap message from #1969 never fired, and the pull request that
replaces the placeholder is itself a guard change, so it cannot repair the
merge base.

**Root cause.** The #1969 fix covered real teams and emails but treated every
bare token as a user. The template's placeholder is a bare token, so the same
adoption-bootstrap class had one more member.

**What changed.** `Approvals.placeholder_owner?` recognizes `OWNER`;
`guard_approval` classifies it as unsupported and prints its own remedy:
replace the placeholder on the base branch outside the check, then update the
pull request. `guard_approval_canary` grows to 62 cases with the placeholder
base. The adoption, guard-files and WF-03 text name the placeholder and the
real ruleset step (a temporary bypass or a ruleset edit, then restore), which
also closes R4-03 (#1995).

**Spec feedback.** None. Related IDs: WF-03.

## 2026-12-06 — v0.72.0 gate — issue #2004

**What happened.** The round-2 v0.72.0 gate audit found R5-01 (S2): the
declaration-derived selector model called the locator-only names
(`dragAndDrop`, `frameLocator`, `locator`) by name alone, so a normal helper
`async function dragAndDrop(...)` in an e2e test was reported as a selector.
This was the third finding on `test_selectors` (#1713, #1993, #2004), so the
loop rule applied to the receiver/application, not the method list.

**Root cause.** The method set came from Playwright's declarations, but the
call shape was still a name heuristic: `ALWAYS_SELECTOR_METHODS.has(name)`
ignored whether the call had a receiver at all.

**What changed.** `test_selectors` applies `locator`/`frameLocator`/
`dragAndDrop` only to member calls; a bare identifier call is a local helper.
`locator` is out of the bare forbidden-name set (the Page/Frame declaration
set and the member rule still cover it). The canary grew to 26 cases with a
legal bare helper for each name; the audit probe still reports seven selector
calls and leaves the safe role/test-id/navigation chains clean.

**Spec feedback.** None. Related IDs: TS-04, TS-07.

## 2026-12-07 — v0.73.0 gate — #2016, #2017, #2018

**What happened.** The gate audit of the #1161 redesign found two S1s in
`script/ci/apply_check`. The guard walked Crass's parse tree for `:at_rule`
nodes, but Crass stops building nodes inside an at-rule block: `@media`,
`@layer`, `@supports`, `@container`, `@scope` and native nested rules keep
their content as `:at_keyword` tokens, so an ordinary
`@media { .card { @apply … } }` passed with `findings=0`. The redesign also
treated an unterminated `/*` as a comment to EOF, which reverted #1194:
Tailwind 4 keeps the rest of the file live and applies the later `@apply`.
The same redesign had flipped five canary expectations to bless those misses.

**Root cause.** The redesign switched to Crass's AST but kept Crass's CSS 2.1
grammar model. Crass 1.0.9 predates native nesting and reports nested rules as
`:error` nodes; treating the AST as "every at-rule is a node" hid the loss.
The canary had no nesting case, and its comment cases were rewritten to match
the parser instead of Tailwind's behaviour.

**What changed.** `script/ci/apply_check` now parses with PostCSS, whose AST
keeps at-rules at every depth, and walks `walkAtRules`; comments, strings and
`url()` stay non-at-rules (#2016). CSS input preprocessing maps CRLF, CR and
FF to newlines, the at-rule-name escapes PostCSS does not resolve are decoded
before parsing (#2018), and an unterminated comment opener is neutralized and
the file parsed again, matching Tailwind (#2017). `crass` leaves the Gemfile;
`postcss` is the direct dev dependency (WF-06). The canary is 30 cases:
restored findings=1 for the five flipped cases, a media block, a layer block,
a nested rule, an escaped at-rule name, and a non-git root.

**Spec feedback.** None. Related IDs: FE-06, TS-07, WF-06.

## 2026-12-07 — v0.75.0 — #1526

**What happened.** `rafelo/no-built-url` reported every slash-leading
template or concatenation outside a URL argument, so `new RegExp(`/${term}/i`)`
(a regex source) and a JSX child such as `{"/" + total}` (display text) failed
lint even though neither builds a URL.

**Root cause.** The bare template/concatenation check evaluated the leading
text only. FE-18 states the form as "starts with an app path", which a regex
source and a display string also do; the guard needs the expression's context
to tell text from a URL.

**What changed.** The bare check skips a RegExp source (the first argument of
`RegExp(...)`/`new RegExp(...)`) and a JSX child expression; a JSX attribute
value stays checked, because a component URL prop such as Inertia's `to` is
not in the attribute allow-list. The spec canaries `` `/${locale}/sign_in` ``
and `"/invoices/" + id` keep reporting, and `eslint_canary` grows to 190 cases
with a regex-source and a display-text legal case.

**Spec feedback.** #2062 asks FE-18 to state the URL-context reading. Related
IDs: FE-18, ARCH-10, TS-07.

## 2026-12-07 — v0.75.0 — #1501

**What happened.** The `rafelo/no-built-url` canary table named one case per
selector family but not one per form: `new URL` and member `window.URL` /
`window.fetch` template, concatenation and cast arguments, a conditional
external base, the page-resolver and formatter `new URL` sites, a standalone
absolute or protocol-relative template/concatenation, and the non-http base
schemes had no case. A later edit could remove a branch and the table stayed
green.

**Root cause.** The 2026-12-01 redesign replaced the selector groups with one
evaluator, but the canaries still followed the old selector list rather than
the evaluator's forms and scheme classes.

**What changed.** `eslint_canary` grows to 214 cases with one bad case per
argument form, receiver (`new URL`, `new window.URL`, `window.fetch`), base
form and scheme class (`HTTPS://`, `ftp:`, `blob:`, `mailto:`, `data:`,
`javascript:`), plus the page-resolver/formatter `new URL` sites and the
standalone absolute/protocol-relative forms. Legal counterparts pin the
variable member forms and the static boundary: an external base held in a
`const` is not evaluated (the 2026-12-01 boundary), so it stays a legal case
rather than a bad one.

**Spec feedback.** None. Related IDs: FE-18, ARCH-10, TS-07.

## 2026-12-07 — v0.75.0 gate — #2070

**What happened.** The v0.75.0 gate audit found the built-URL sink list
narrower than FE-18: `router.get`/`post`/`put`/`patch`/`delete`, the
`useForm` helpers, `window.open`, `navigator.sendBeacon`, `xhr.open`,
`new EventSource`/`Worker`/`Request`, `<object data>`, `window.location =` and
`location.pathname =` reported nothing. It also found `inUrlContext` treated
every node inside any `.fetch` call as the URL argument, so a template in the
fetch options escaped the bare check, and that a URL case's exact count was
optional and counted other rules' messages.

**Root cause.** #1525 added exactly the three sink names its canaries named
(`router.visit`, `location.href`, `history.pushState`); the sink set lived in
two hand-picked lists (objects and methods) that the visitor, `inUrlContext`
and the canary table each read differently. `inUrlContext` checked the call
type, not argument identity.

**What changed.** One sink table now drives the visitor, `inUrlContext` and the
canary table: receiver → methods (`router`, `form`, `window`, `location`,
`history`, `navigator`), the `xhr.open("GET", url)` second argument, the four
URL constructors, the JSX URL attributes plus `<object data>`, and the
`location.href`/`location.pathname`/`window.location` assignments. Context is
argument identity for fetch, navigation, xhr and constructors. Every
`rafelo/no-built-url` case must carry `count`, and the count filters by the
case's expected rules. `eslint_canary` grows to 238 cases, one per sink form
and attribute. The text predicate is unchanged: the gate's finding 1 (text one
variable or helper away still reports) waits for the #2062 spec answer and
carries as #2081.

**Spec feedback.** #2062 stays open; #2080 asks about `mailto:`/`tel:`.
Related IDs: FE-18, ARCH-10, TS-07.

## 2026-12-07 — v0.75.0 gate — #2071

**What happened.** `script/ci/frontend_urls` scanned the frontend text for
four conditions: `dangerouslySetInnerHTML`, an `@engines/` import outside the
page resolver, `import.meta.glob` outside the page resolver, and any
`@inertiajs/` import in design_system outside `link.tsx`/`deferred.tsx`. The
last one contradicted FE-03 and the ESLint `designSystemInertia` allow-list:
it keyed on the file name, not the imported names, so a valid
`deferred_section.tsx` importing only `Deferred` failed `bin/ci`. The gate
audit also showed the text scan false-positives comments and its canary only
checked the exit status.

**Root cause.** The scan was a second owner beside ESLint for every condition,
with a hand-written file-name policy that drifted from the rule three other
places already enforced. #1532 canaried the conditions but pinned the wrong
Inertia contract; #2071 is the second audit in a row on this component, so
section 5's loop rule applies.

**What changed.** The scan and its canary are retired. Each condition has one
owner in `eslint.config.mjs`, proven by `eslint_canary` at real paths:
`react/no-danger` (dangerous HTML + safe HTML), the `@engines/*` import group
(bad import + page-resolver print-config), the `import.meta.glob` selector
(bad glob + page-resolver legal), and the `designSystemInertia` import
allow-list (bad imports + Link/Deferred legal). ESLint also checks tests; the
dynamic `@engines/` import and raw-HTML property gaps the retirement left were
closed by #2089 (`rafelo/no-engines-imports`, `rafelo/no-dangerous-html`). The
FE-18 traceability row names the ESLint rules and drops `frontend_urls`;
`config/ci.rb` loses both steps.

**Spec feedback.** None. Related IDs: FE-03, FE-18, ARCH-10, TS-07.

## 2026-12-07 — v0.75.0 gate round 2 — #2084

**What happened.** The round-2 audit of the #2070 redesign found two S2s. A
`customer.location = "https://..."` data assignment was reported because the
new `location` branch accepted any identifier receiver; and a `useForm` result
was caught only when the receiver was literally named `form`, so
`const signIn = useForm({}); signIn.post("/orders")`, a destructured
`post("/orders")`, `form.submit("post", "/orders")` and
`form.transform(...).post("/orders")` all passed.

**Root cause.** The location branch tested the receiver's type, not its root
object; the form row was another name in the sink table, and `useForm` returns
an ordinary object, so the name carries no information about the binding.

**What changed.** `isLocationObject`/`locationTarget` require the root object
to be `window`, `document`, `globalThis` or `self` (so `window.top.location`
still counts and `customer.location` does not). `isFormHelper` resolves the
binding through ESLint's scope: a `useForm(...)` call, a variable bound to one,
a destructured binding from one, or a chained `.transform()`; `submit(method,
url)` takes its URL second. The `form` name row stays as the conservative
fallback for an object not bound to `useForm`. New canaries: five form cases
(9 `no-built-url` reports; the batch's 14 messages include five
`react-hooks/rules-of-hooks`) and two legal cases (`useForm` with a dynamic target, a
`customer.location` field); `eslint_canary` 238 → 244.

**Spec feedback.** None. Related IDs: FE-18, ARCH-10, TS-07.

## 2026-12-08 — FE-11 punctuation in feature JSX — #1493

**What happened.** `react/jsx-no-literals` allows only `·`, so a feature that
puts `—`, `:`, `,` or `→` in a JSX text node is reported even though the text
is punctuation, not translatable copy.

**Decision.** The round-4 order says no wider `allowedStrings`. Punctuation
that is not copy goes in a JSX expression (`{" — "}`) and `allowedStrings`
stays exactly `["·"]`, the separator the design system renders between two
ids. `eslint_canary` pins that set on every feature path and rejects
`noStrings: true`; a punctuation text node still fails and the expression form
passes.

**Spec feedback.** None; 09's FE-11 row already says the options are verified
when adopting. Related IDs: FE-11, TS-07.

## 2026-12-08 — v0.77.0 — #2081

**What happened.** `rafelo/no-built-url` reported a slash-leading template or
concatenation in display contexts one step away from the two #1526
exemptions: a variable rendered as JSX text, an argument of `t(...)`, a
non-URL attribute of an intrinsic element, a `.map` callback and a string
method argument all failed lint even though they render text.

**Root cause.** The bare check decided from the expression's own leading text
and two neighbouring parent node types; it never followed the value to where
it is consumed. The spec said "starts with an app path" without saying which
uses are URL contexts, so #2062 asked, and the owner chose URL contexts.

**What changed.** One consumption classifier follows the value out of the
expression: through wrappers and composition, into a JSX child, a non-URL
attribute of an intrinsic element, a string-method argument or result, the
`t` helper, a `.map`/`.flatMap` result, or a variable binding. A binding is
text only when it is not exported and every read use is text; an exported
binding, an export specifier, or a URL sink keeps the report. The feature
canaries grow by six legal cases and six bad cases (exported declaration,
re-export, three sink variables, a component URL prop); reducing the
classifier to "every variable is text" makes ten URL cases stop reporting,
and the old rule makes the six legal cases fail. `eslint_canary` 246 → 258,
and `05_frontend.md`'s FE-18 sentence states the URL-context reading (owner
answer in #2062).

**Gate fix (#2128).** The v0.77.0 audit found the predicate still trusted
method and helper names alone: a custom `api.fetch`, a `cache.match`, a
`service.replace`, a local function `t`, and an SVG `xlink:href` were read as
text, so a URL build could merge, and the String result methods (`toString`,
`charAt`, `repeat`, `at`, `toLocaleLowerCase`, `toLocaleUpperCase`,
`valueOf`) still reported although FE-18 accepts a result. The class fix
requires a string receiver for a string method, keeps only the Cache API
`cache.fetch` as text, resolves the `t` import source, treats `xlink:href` as
a URL attribute, and completes the String result set; the canaries add one
bad case per misread form and the result forms, with the URL continuation
still reporting. `eslint_canary` 258 → 266. A name-based text predicate is a
guard hole: the receiver, the import and the full result set are the class.

**Round-2 residuals (#2134).** The round-2 audit of #2133 found the receiver
fix still missed a direct custom `api.fetch` argument, typed member/`this`/
union receivers, the namespace `i18n.t`, and (as an S3) crashed on a cyclic
initializer; a call result was still classified by method name alone. The
class fix makes `inUrlContext` use the same sink table as the visitor,
resolves same-file type literals/interfaces/class properties and `this`,
accepts `string | undefined`/`null`, carries a `seen` set, accepts only the
named `t` import or the namespace `i18n.t`, and requires a string receiver
for a string-result call (except `join`/`toString`/`toLocaleString`).
`eslint_canary` 266 → 272; the six new cases fail on the #2133 rule (the
cyclic one crashes it) and the old rule still misses three.

**Spec feedback.** #2062 is closed with the wording. Related IDs: FE-18,
ARCH-10, TS-07.

## 2026-12-08 — no-built-url text predicate redesign — #2136

**What happened.** The v0.77.0 gate drew three rounds of findings on
`rafelo/no-built-url` and the loop rule applied: the same-file type resolver
did not unwrap exported declarations or follow interface `extends`, a typed
`string[]` `at()` result reported, the `seen` set was a global visited set
instead of a recursion path, the Cache API `fetch` exemption recognised only
a receiver rooted at `cache`/`caches`, and `toLocaleString` was accepted by
the receiver check but absent from the consumption result set.

**Root cause.** The predicate grew by node patches around a name-based
receiver check. The class is the text-use model itself: FE-18's six forms need
one receiver/type source, and a type lookup needs a path, not a visited list.

**What changed.** One same-file type source indexes top-level interfaces, type
aliases and classes with export wrappers unwrapped; an interface resolves its
own members and every `extends` parent; a class resolves `this` and `new`
instances; a `string[]`/`ReadonlyArray<string>` receiver makes `at()` a
string. Every recursive branch carries its own path copy, so the cycle guard
does not mistake a second reference for a cycle. The Cache API exemption is a
receiver predicate over the global `caches`, `caches.open(...)`
(awaited, then-called, or assigned) and `Cache`/`CacheStorage` annotations,
so a custom object named `cache`, a shadowed `Cache` type or `caches`
variable, or a custom `cache` property still reports. The String sets are the
full prototype sets, including `toLocaleString` on the result path and
`.map`/`.flatMap` function-expression callbacks. The canaries add one case per
class: exported and inherited types, class instances, string arrays, cache
property/opened/promised receivers, the locale result, the duplicate binding,
the map function callback, a bad `string | number` union, a custom cache
member, a custom cache name, shadowed cache receivers, and a map result passed
to a fetch sink. `eslint_canary` 272 → 287; the ten legal cases fail on the
old rule, and `.some` in the union check, a name-only cache receiver, or the
old `inUrlContext` suppression each fail a bad case.

**Spec feedback.** None; FE-18's sentence is the source. Related IDs: FE-18,
ARCH-10, TS-07. Fixes #2129 (the `.map` function callback) in the same class.

## 2026-12-08 — no-built-url's type source is the TypeScript checker — #2149

**What happened.** The gate #2146 audit found the #2136 redesign still resolved
types from the same file only: a legal text use reported when the receiver came
from an imported type, a `Row | undefined` optional chain, an inferred `.map`
callback parameter or a named `.map` callback, and an app's imported, global or
shadowed `Cache` type was exempted as the DOM Cache, so a built URL in its
`fetch` merged. The component had drawn findings in two gates in a row, so the
loop rule applied again.

**Root cause.** The text-use and Cache models asked the AST for types. FE-18's
six forms are about the type a value has, and the project already builds that
type in the TypeScript program the ESLint parser configures.

**What changed.** One type oracle over the parser's `projectService` program:
`isStringExpression`/`isStringArrayExpression` ask the checker (string,
`string | undefined`, string arrays, imported and inferred types), and the
same-file index stays only as the fallback for a file without a program. A
`.map`/`.flatMap` callback counts whether inline or named, when every read
reference of the function is the first argument of one. The Cache exemption is
now provable: `Cache`/`CacheStorage`/`caches` are exempt only when every
declaration of the resolved type comes from TypeScript's DOM lib; an imported,
global-merged or shadowed type of the same name reports. Canaries add one per
class: imported type text use, `Row | undefined`, inferred map callback, named
map callback (four legal cases) and a global-merged `Cache` fetch (one bad
case). `eslint_canary` 287 → 292; all five fail on the old rule (four false
positives, one false negative).

**Spec feedback.** None; FE-18's text is the source. Related IDs: FE-18,
ARCH-10, TS-07.

## 2026-12-09 — a named map callback needs every use to be text — #2161

**What happened.** The gate #2146 round-2 audit found the named-callback
exemption added in #2149 followed only the first read reference of the
function and ignored the export clause. One helper used in a text map and in a
map whose result reached an `href` was exempt when the text map came first and
reported when it came second; an exported helper used in a map was exempt.

**Root cause.** Two places decided the same question with different strength:
`mappedCall` pre-approved the function on "every reference is a `.map` first
argument", then `consumption` followed one call's result. FE-18 asks every use
to render text.

**What changed.** One proof, as `bindingUse` gives a variable: a named callback
is text only when every read reference is the first argument of a `.map`/
`.flatMap` call **and** `consumption` of every such call is `"text"`. An
exported function declaration or exported `const` is `"other"`. Inline
callbacks keep the single-call continuation. Three bad canaries pin the
classes: a text map followed by a URL map, an exported function declaration
used in a map, and an exported `const` arrow used in a map; all three report
0 on the pre-fix rule. `eslint_canary` 292 → 295; the traceability rows move
287 → 295.

## 2026-12-09 — the consumption walk is a cycle-safe fixpoint — #2167

**What happened.** The gate #2146 round-3 audit found the every-use proof added
in #2165 had no cycle guard: a private recursive `.map` helper with a text map
above its declaration and a self-map inside its return sent `consumption` into
itself until V8 threw `RangeError: Maximum call stack size exceeded`; ESLint
exited 2 and the lint lane failed on valid, FE-18-compliant code. The pre-fix
rule passed the same file. The component had now drawn findings in three
consecutive fix rounds, so the loop rule applied.

**Root cause.** Cycle protection was per caller (`bindingUse` threads a `seen`
set; `namedCallbackIsText` accepted one but never extended it). Every new
caller had to remember the guard, and the latest one did not.

**What changed.** One cycle-safe classifier: `consumption` marks a node
in-progress, answers `"other"` when the same node is reached again before its
result is known (fail closed), and memoizes the result once known. The walk is
a fixpoint by construction, so a recursive binding, type or map helper
terminates without threading a visited set; `consumptionWalk` keeps the
branches. A legal canary with the recursive tree helper aborts the whole
canary run on the pre-fix rule (the batch reports `batch lint failed`) and
passes now. `eslint_canary` 295 → 296; the traceability rows move to 296.

**Spec feedback.** None; FE-18's every-use rule and TS-07's "a crash fails the
canary" are the source. Related IDs: FE-18, ARCH-10, TS-07.


**Spec feedback.** None; FE-18's "every use" and export clauses are the
source. Related IDs: FE-18, ARCH-10, TS-07.

## 2026-12-08 — CallBudget's one construction path — #1363

**What happened.** `CallBudget` drew findings in two gates in a row
(#444/#445/#447 and #1350/#1354/#1355). The v0.51.0 compatibility fix left two
residuals: the restored `deadline=` accepted `nil`, so a later `consume!`
raised `NoMethodError` from the clock arithmetic, and `CallBudget.default`
pre-filled a deadline, so the v0.50.0 `budget.deadline ||=` silently kept the
default instead of the caller's deadline. #1351 was the overdue removal of
that compatibility writer.

**Root cause.** Three construction shapes (positional, legacy keyword, and the
`default`/`job` factories) each carried their own deadline and limits rules.
A fix to one shape left the others, and a refresh with no configured limit
borrowed the page limit.

**What changed.** One `CallBudget::Limits` value object validates both shapes
and both counters: string and symbol keys normalize to one form, every limit
is a positive integer, an unknown upstream raises against the declared
upstreams (a missing map is a configuration error, not "unknown keyword"),
and refresh no longer falls back to the page limit. One deadline rule:
`default(deadline:)`, `job(deadline:)` and the positional form require a
deadline; only the v0.23.0 keyword form (`CallBudget.new(api: 3)`) gets a
fresh request deadline until #455's support window is decided. The
`deadline=` writer is removed (#1351).

**Migration note.** A v0.50.0 app-owned controller that did
`budget = CallBudget.default; budget.deadline ||= request_deadline` replaces
those two lines with `CallBudget.default(deadline: request_deadline)`. A
budget that refreshes must pass `refresh_limits:` explicitly, or use
`CallBudget.default`/`job`, which take both counters from
`config/budgets.yml`.

**Spec feedback.** None; BE-16's text is the source. Related IDs: BE-16,
ARCH-05. Fixes #1351.


## 2026-12-08 — budgets.yml values at boot — #1361

**What happened.** `Budgets#validate!` checked presence only. A limit of `0`
or `-1` booted and then throttled every call; `"3"` booted and raised a
comparison error at the first request instead of naming the file.

**What changed.** `validate!` now requires each of the three sections to be a
mapping and every limit to be a positive `Integer`, with the file, key, and
upstream in the message. `CallBudget::Limits` keeps the constructor check;
the boot check fails first and names `config/budgets.yml`. Specs cover `0`,
`-1`, `"3"`, and a section that is not a mapping. Related IDs: BE-16.

## 2026-12-08 — one budget validator at boot and on the request path — #2151

**What happened.** The gate #2146 audit found the two validators had drifted:
`Budgets#validate!` checked only missing names and values, while
`CallBudget::Limits` also rejected an unknown name. An adopter who removed an
upstream from `config/upstreams.yml` but left its budget entry booted green
and then 500ed every request; a non-mapping `defaults`/`jobs` container raised
`NoMethodError` instead of naming the file.

**What changed.** `Budgets#validate!` validates the `defaults` and `jobs`
containers, requires every declared upstream in each section, and then builds
`CallBudget::Limits` per section, translating its `ArgumentError` into a
`config/budgets.yml <section>: ...` message. The boot check and the request
path now use one validator, so an extra key (`archive`), a missing key, a
non-mapping section and a non-positive value all fail at boot with the file
and section named. `budgets.rb` requires `call_budget.rb` because the engine's
initializer runs before that model autoloads. Specs cover an extra key in
each of the three sections, both non-mapping containers, and the value forms.
Related IDs: BE-16, BE-08.


## 2026-12-08 — a malformed downloads mapping before database.yml — #1450

**What happened.** `config/database.yml` read
`core.dig("downloads", "max_concurrent")` itself, so `downloads: "two"` raised
a raw `TypeError` from the ERB (or `.to_i` computed `0`) before
`Rafelo::Core::Downloads` could name the file.

**What changed.** `config/database.yml` requires the engine's reader and calls
`Rafelo::Core::Downloads.max_concurrent(core)`, so the boot path raises the
same "config/core.yml downloads must be a mapping with max_concurrent" (or
"must be a positive integer") message. `spec/config/database_config_spec.rb`
evaluates the ERB with a scalar and with a malformed value.

**Migration note.** An adopter whose app-owned `config/database.yml` still
holds the raw `dig` replaces those lines with the `require` of
`engines/core/lib/rafelo/core/downloads` and
`Rafelo::Core::Downloads.max_concurrent(core)`, as the template now does.
Related IDs: BE-08, BE-21.

## 2026-12-08 — connection totals from the configured values — #1451

**What happened.** `spec/core/connections_spec.rb` hardcoded the pool totals
(`2 * 12 + 2 + 5 + 2 + 2` and its multi-host form) and the canary message
"primary pool is 12". An adopter who changed the download cap or the executor
size got correct production arithmetic and a red kernel spec.

**What changed.** The total example sums the report's process kinds, and a new
example derives each kind's count and capacity from the deploy, queue, and
runtime values: Puma threads, `WEB_CONCURRENCY`, worker threads and processes,
and the queue hosts. The pool canary reads the primary pool under the
profile's own environment. Related IDs: BE-21, TS-02.

## 2026-12-08 — the pool's exclusive borrow proof — #1675

**What happened.** The concurrency spec recorded only the number of active
borrowers, so a factory that returned one connection for two slots, or a
double release that put one connection in the pool twice, passed.

**What changed.** The proof records the connection object each active borrower
holds and fails when an object is already active. A shared-factory canary and
a double-release canary must fail the proof, and the real two-slot pool
passes. The borrower count is held inside its block until all borrowers are
active, so the overlap is deterministic. Related IDs: BE-05, BE-21, TS-07.

## 2026-12-08 — the Puma thread proof reads the file it names — #1676

**What happened.** The BE-21 spec matched one exact single-line
`ENV.fetch("RAILS_MAX_THREADS", 3)` line, so an adopter's standard block form,
trailing space or CRLF raised "config/puma.rb does not read
RAILS_MAX_THREADS". The core.yml canary passed an in-memory hash, so it never
exercised the file loader.

**What changed.** The loader accepts the argument and block forms with any
spacing or either line ending and has a missing-read canary. The core.yml
canary writes a temp file and loads it through the same loader. The 02 text
states what the spec checks instead of claiming `core.yml` never holds a
literal. Related IDs: BE-21, TS-07.

## 2026-12-08 — the Puma proof parses the file — #2150

**What happened.** The gate #2146 audit found #1676's fix was not end-to-end:
the suite still asserted the exact argument-form string, and the loader's
unanchored regex read a commented-out line, so a file with
`# threads_count = ENV.fetch("RAILS_MAX_THREADS", 3)` beside an active
`threads_count = 9` was read as 3 while Puma ran 9 threads.

**What changed.** The loader parses `config/puma.rb` with Prism and reads the
last assignment to `threads_count`; only the two standard `ENV.fetch` forms
are accepted (argument or block, any spacing, either line ending), and a
comment, a literal or an unknown call raises the named BE-21 error. The
exact-string example becomes an evaluated-value check per deploy profile, and
a new canary proves a commented-out `ENV.fetch` cannot stand in for the real
assignment. Related IDs: BE-21, TS-07.

## 2026-12-09 — the Puma proof reads the ordinary Ruby spellings — #2162

**What happened.** The gate #2146 round-2 audit found #2150's Prism loader
rejected spellings the old regex accepted:
`ENV.fetch("RAILS_MAX_THREADS", 3).to_i` (the same `.to_i` the repo's own
`config/database.yml` uses), a parenthesized value, `||=`/`&&=`, and the
direct `threads ENV.fetch(...)` DSL call. A valid config failed `bin/check`
with "does not read RAILS_MAX_THREADS", which was false.

**What changed.** The loader unwraps `Prism::ParenthesesNode`, `Integer(...)`
and `.to_i`, reads `||=`/`&&=` writes to `threads_count`, and uses the
`threads` DSL call's first argument when there is no assignment. The value
must still be the `ENV.fetch("RAILS_MAX_THREADS", n)` argument or block form;
a literal, a comment, an arithmetic expression or another env var fails
closed, and the error now names the expected form. Each accepted spelling has
a canary, plus one for `ENV.fetch(...) + 1`. The 02 text lists them. Related
IDs: BE-21, TS-07.


## 2026-12-10 — the updater records its pass — #1581

**What happened.** The `--continue` flow drew five findings: it wrote the
target version for a tree it could not prove it had merged (#1581), a
`--base-version` equal to the target made the app-owned pass a no-op (#1611),
its message claimed a conflict resolution that did not happen (#1615), its
refusal hint dropped the requested `--include` folders (#1623), and the
refusal spec covered only one of the three flags (#1624). The loop rule
therefore applied, and this change redesigns the flow instead of patching the
messages.

**What changed.** `bin/kernel_update` writes `tmp/kernel_update.json` before
the first file write, with the target, the base, the requested includes and
flags, and a phase (`merging`, `conflicted`, or `merged`); it removes the
record only after the generated docs and `KERNEL_VERSION` are written.
`--continue` requires a record for the target, refuses a `merging` record,
checks the conflict markers, then finishes the pass and names the conflicts it
ended. A second pass refuses to start over a record. `--continue` with a merge
flag refuses and prints the full command, including every requested
`--include` folder and the recorded base; a `--base-version` equal to the
target is refused by name. A version-equal `--continue` with no record still
regenerates the tables (the #1067 recovery) and claims no merge. The specs
cover the interrupted, conflicted, docs-failed, and retried cases and
parameterise the three refused flags. Related IDs: GEN-07.

## 2026-12-10 — the update regenerates the design-system API — #2249

**What happened.** The N-1 adoption update went red after #1710: the update
carries `spec/core/modules_spec.rb`, which reads
`engines/design_system/config/icon_names.json`, but no update step wrote that
file, so the updated app failed the spec with `ENOENT`. The job was skipped on
#1710's own pull request because it runs only when the updater or a payload
path changes, and it first ran on the #1581 pull request.

**What changed.** Every completed pass (a clean merge, `--continue`, and a
version-equal run) now also runs the app's own `npm run api:generate`, the
same way it already ran `docs:generate`; a missing script is skipped with a
named reason, a failure of a merge or `--continue` pass leaves the record for
`--continue`. The GEN-07 text names both generators, and two specs cover the
generated icon map and the failure path. Related IDs: FE-17, FE-21, GEN-07.

## 2026-12-10 — the update recovery names the whole pass — #2254

**What happened.** The pass record stored the base, the include folders and
the merge flags, but the recovery message read only the base: an interrupted
`--app-owned --include design_system/app/frontend` pass was recovered without
those flags, so those paths stayed at the base while `KERNEL_VERSION` reached
the target. The `--continue` merge-flag hint named a merge pass that the
still-present record refused. The gate audit rated the recovery S2, and the
updater's recovery had drawn findings in two gates in a row, so the loop rule
applied.

**What changed.** One builder, `merge_command`/`recovery_command`, derives the
recovery command from the record: target, base, include folders, merge flags
and the local sources, which the record now also stores. The `merging`
message prints that command and warns before the blanket restore; the
`--continue` merge-flag refusal names the finish step first, then the refresh
pass. The follow-up #2275 adds the invocation root to every printed command
and makes the flags hint read the record's target, sources and conflicts; a
spec runs the exact printed string through the app's own `bin/kernel_update`.
An unknown record phase is refused instead of completed. Related IDs: GEN-07,
TS-03.

## 2026-12-10 — the version-equal pass has one contract — #1582

**What happened.** The version-equal recovery drew five findings: it could
not carry a new docs toolchain file (#1582), its specs could reach the network
when the fast path was removed (#1583), it did not check conflict markers
(#1596), its refusal spec covered only `--app-owned` (#1606), and it silently
ignored `--source`/`--base-source` (#1612). The loop rule applied: five
findings on one flow.

**What changed.** A version-equal run is a refresh: it installs no kernel
file, refuses conflict markers before regenerating, and warns that source
overrides are unused (only a merge pass reads them). The merge pass with
`--base-version <previous>` is the documented way to install a missing
updater file on a tree already at the target; the specs pass explicit release
fixtures so a removed fast path cannot reach GitHub, cover the three refused
flags, the marker case, and the merge pass that installs a new
`script/docs`/`tsconfig` file. Related IDs: GEN-07, CT-09, TS-03.

## 2026-12-10 — the N+1 scan counts each unit once — #2291

**What happened.** TS-02 marked Prosopite enforced, but the gem was not
installed and nothing scanned. Adding it exposed two kinds of repetition that
are not an N+1: a request spec that makes several requests repeated the
session lookup from the same line, and a job that must re-read the session
before every upstream call (BE-19) repeated that read per page.

**What changed.** `Gemfile` pins `prosopite` 2.5.0 in the test group;
`spec/rails_helper.rb` sets `Prosopite.raise = true` and scans each example;
`spec/enforcement/prosopite_canary_spec.rb` proves a loop raises and one query
does not. `spec/support/prosopite_helpers.rb` scans each request, job run and
fixture lookup in its own `Prosopite.n_plus_one_queries` block, so one unit's
query is never another unit's N+1; the example-level scan still covers the
rest. The example-order export spec asserts that the only repeated query is
BE-19's session read. `UpstreamClient#request_headers` reads the token once
instead of twice.

**Spec question.** TS-02 and BE-19 both apply to a multi-page job; the reading
above keeps the per-call read and counts no other repeat. #2297 asks the
spec owner to state the unit. Related IDs: TS-02, BE-19, TS-05.

## 2026-12-10 — the adopted tree supplies the updater, so it is trusted — #1591

**What happened.** The version-equal and `--continue` passes run the app's own
generators (`docs:generate`, `api:generate`, `aliases:generate`,
`graph:generate`). Audit D asked whether that executes app code a read-only
pass did not run before, and whether a tree the updater did not author is
therefore trusted.

**What changed.** GEN-07 now records the trust model. `bin/kernel_update` is
itself a file of the adopted tree, as are the `script/ci/` scripts it reads
and the `package.json` scripts it runs, so a tree that can subvert
`docs:generate` can subvert the updater before that step. The pass adds no
trust boundary over `bin/ci`; the containment it enforces is on writes, which
never leave the root (SEC-13). No flag gates the generators: a flag would not
narrow what the tree's own updater may run.

**Spec question.** #2314 asks the spec owner to confirm that GEN-07 puts the
adopted tree inside the boundary, so the generators may run on every pass
including version-equal. Related IDs: GEN-07, SEC-13.

## 2026-12-03 — a required check that cannot start — #1750 (spec-owner review)

**What happened.** From 2026-12-02 22:55 UTC, `pr-check / check` ended in
`startup_failure` on every pull request. The supervisor merged #1743–#1747
through the ruleset's admin bypass, so their title, milestone and label checks
never ran. Five Dependabot pull requests sat blocked. On 2026-12-11 the same
failure hit the oss-kit repository's own pr-check.

**Root cause.** Since 2026-12-02 GitHub blocks `pull_request_target` on public
repositories unless an Actions event policy allows it. pr-check runs on that
event. A check that cannot start is not a failed check, so nothing in the
pipeline named the cause, and the bypass turned "blocked" into "merged".

**What changed.** The owner chose a repository Actions event policy that
allows `pull_request_target` for `.github/workflows/pr-check.yml` only. The
oss-kit repository got the same policy, scoped to its own pr-check caller. The
bypass-merged pull requests were reviewed afterwards: their titles follow
Conventional Commits and none loosened a guard. The monitor now treats a
`startup_failure` on a required check, or a merge through the bypass, as a
finding to explain before anything else.

**Spec feedback.** None. Related IDs: WF-03; protocol section 11.

## 2026-12-04 — a guard pull request is reviewed by its old condition — #1814, #1800 (spec-owner review)

**What happened.**
- #1808 changed the default secrets-example check from "must exist" to "check
  it when present". The same pull request rewrote the OPS-06 wording in
  `09_enforcement.md`, `13_operations.md` and `docs/deployment.md` to match,
  and its description did not mention the change. Its tests stayed green.
  The monitor found it only by diffing the old condition (#1814, fixed by
  #1827).
- #1813 moved the `SECRET_KEY_BASE` name check from the raw file to the
  rendered config, which dropped a name used only inside ERB code (#1836).
- The monitor reviewed #1793 for loosening and passed it. The v0.65.0 gate
  then found S2 #1800: `json_request?` read `params[:format]`, which includes
  body params, so a body field changed a JSON 401 into a 303.
- #2258 sat `blocked` because protocol section 7 said never to edit a spec
  copy, while the supervisor was already editing `08_generators.md` in the
  pull requests whose code the edits described.

**Root cause.** A pull request may change a guard, its spec copy and its own
test in one diff, and the description is written by the same author. A review
that reads the description, or that looks only for loosening, accepts all
three. The protocol's "never edit a spec copy" rule did not match practice, so
it neither stopped the #1808 rewrite nor allowed the #2258 edit.

**What changed.**
- The monitor diffs every removed or changed condition in a guard file
  against the version before the merge, and it reviews correctness against
  the issue and the spec, not only loosening.
- Owner decision 2026-12-10 (#2278, PR #2279): protocol section 7 lets the
  supervisor edit any spec copy, 09 included, only in the pull request whose
  code the edit describes, and only to add detail or tighten. A loosening goes
  to the owner. The monitor diffs `docs/architecture/` in every merged pull
  request.
- The gate stays the backstop for what a review misses.

**Spec feedback.** None; the rule is in the protocol. Related IDs: OPS-06,
SEC-07, TS-07; protocol sections 7 and 11.

## 2026-12-04 — round 4: sweep the backlog, then plan it by component — #1787, #1788 (owner request)

**What happened.** Round 3 ended with `final_audit: PASS` while about 220
issues stayed open, most of them S3s that the round-3 rule kept out of the
plan. The owner asked to clear them, but not by working the list in issue
order.

**What changed.**
- #1787 added a sweep before any planning. Each open issue was closed as
  fixed, obsolete or duplicate with evidence, or kept. Result: 7 fixed, 10
  duplicates, 203 kept, recorded on #1787.
- The spec-owner session wrote the plan for the kept issues (#1788, PR #1790):
  21 phases in protocol section 4's order, grouped by component, milestones
  filled to 7, redesign-first issues ahead of the patches they replace (the
  section 5 loop rule), and a rule that a guard-narrowing fix quotes its rule
  text.
- Round 4 ran from v0.65.0 to v0.85.0. The v0.85.0 gate found no S1 or S2.

**What the record shows.** The sweep removed duplicates that an
issue-by-issue walk would have fixed twice. Redesign-first ordering ended the
patch loops on `cache_keys` (#1877) and the role-query guard (#1718). It did
not stop every repeat: the kernel locale specs drew the same class of finding
in three gates (#2201, #2224, #2228). Round 4 also ended with about 135 S3s
still parked under #1787's rule, which the readiness entry below addresses.

**Spec feedback.** None. Related IDs: WF-02; protocol sections 4, 5 and 9.

## 2026-12-09 — a narrow reading can still be the owner's decision — #2080, #2132, #2230 (spec owner)

**What happened.**
- #2080 asked whether FE-18 allows `mailto:` and `tel:` links. The spec owner
  kept both guards and stated a product limit, contact details render as text
  (PR #2147), because that loosened nothing. The owner
  reversed it the next day: contact links are standard web behaviour. #2177
  and spec PR #2178 added them as server-built props.
- #2132 asked whether a nullable `*Id` may pass `contracts:check` (CT-02). The
  first draft treated it as a clarification. It accepts input that the check
  refused before, so it loosens a guard; it went to the owner, who chose a
  narrower form (#2175, #2176).
- #2230 asked to record that a chart re-inits after a failed init (FE-08).
  The MUST text said "once per mount", so the exception relaxes the text as
  written; it went to the owner (#2248).

**Root cause.** Protocol section 11 point 2 sorts a reading by whether it
loosens a guard. Two other kinds also belong to the owner: a reading that
takes away product behaviour an adopter expects, and one that relaxes MUST
wording, even when it describes code that already shipped.

**What changed.** In practice the spec owner now asks the owner when a
reading removes a capability, accepts more input than a check accepted
before, or relaxes MUST wording, and decides alone only when the reading adds
detail or tightens.

**Spec feedback.** None for the rules: the decisions are in FE-18 (#2178),
CT-02 (#2176) and FE-08 (#2248). Section 11 point 2 could name the two extra
kinds; changing the protocol is the owner's decision. Related IDs: FE-18,
CT-02, FE-08; protocol section 11.

## 2026-12-10 — status posts that the owner never sees — #611, #1786, #2273, #2285 (owner request)

**What happened.** `report.sh` posted an hourly status comment on #611; by
2026-12-10 the thread had more than 480 comments. On 2026-12-04 the reports
showed a stale "Last run" and a false `STUCK`, because plain `grep` under
cron's C locale stopped at the NUL bytes in `supervisor.log` (#1786, fixed
with `grep -a`). The spec-owner monitor caught it by reading the reports
against the log, not because the thread alerted anyone.

**Root cause.**
- The comments are posted with the owner's own account, and GitHub does not
  notify a person about their own comments. The channel reached nobody.
- An hourly routine post makes the one post that matters, a stop or a stall,
  look like all the others.

**What changed.**
- #2273 (PR #2274): `report.sh` posts to #611 only when the supervisor stops,
  pauses or stalls, and when it resumes. #611 became the alert thread.
- #2285 (PR #2286): `report.sh` also sends a push heartbeat when the
  supervisor state holds a push URL: up when healthy, down with the reason.
  The URL stays outside the repository. The heartbeat is wired, but it
  notifies a person only once the owner configures the monitoring service and
  the URL; until then a stop still reaches nobody unless the monitor sees it.

**Spec feedback.** None; this is repository tooling. The lesson: an alert must
go through a channel that notifies a person, and it must not be buried in
routine posts.

## 2026-12-10 — ready means no finding left to make — #2266 (owner request)

**What happened.** Round 4 was about to clear its plan, and #1787's rule ("an
S3 stays in Backlog, outside the plan") still kept every S3 outside it. About 135 S3s were open. The owner's
words: Rafelo is ready for real use only when the remaining work is version
updates and fixes for library changes; "if we can still find it, an adopter
will".

**Root cause.** "The plan is done" had become the stop condition, and the plan
excluded most open findings. A clean final audit therefore meant "done with
the plan", not "ready".

**What changed.** Owner decision 2026-12-10 (#2266, PR #2267):
- Round 5 follows round 4 without a stop. Its plan is every open issue except
  #614 and #611, and findings filed during round 5 join it.
- Exit bar: two consecutive gates admit no new finding from the spec or the
  repository's own code, and at most 5 such issues stay open. Findings caused
  by a dependency do not count. The final gate and the trials run once, at
  the end of round 5.
- Evidence rules, because the count can fall without a fix: a not-planned
  closure needs evidence that the issue is obsolete or a duplicate; a
  `dependencies` label names the dependency and its version change; a new
  `blocked` label still counts. The monitor reopens any closure without
  evidence.
- A sense review: the spec-owner session looks for what does not make sense
  (contradicting rules, mechanisms that serve no rule, needless complexity,
  misleading docs), files each finding, and the supervisor fixes it.

**Spec feedback.** None; the rules are in protocol section 9. Related IDs:
WF-02, WF-04.

## 2026-12-10 — the documents claim more than the code does — #2291, #2294 (sense review)

**What happened.** The first slices of the round-5 sense review read the
protocol and the spec against the repository:
- TS-02 and the 09 row marked the N+1 scan enforced with a canary, and two
  guards policed its skip forms, but Prosopite was not installed (#2291, fixed
  by #2298; the per-request canary is #2329).
- CT-08 and the 09 gate list name an unused-key check, but i18n-tasks is not
  installed, so the step never runs (#2294).
- ADR-30 does not name Stoplight, and the dependency excerpts in
  `00_README.md` list gems and npm packages and versions that differ from the
  lockfiles (#2292).
- The ADR lifecycle says the template is "not released" after more than 80
  releases (#2293). The README's clone tag said v0.55.0 while v0.82.0 was out
  (#2282, fixed by #2296).
- `final_audit.sh` checks fixed milestone and release ranges (#2269). The
  provenance inventory and the development README index are stale (#2271,
  #2272).

**Root cause.** The gates audit code against the spec. Nothing audits the
spec, the enforcement table or the maintainer docs against the code. A 09 row
that says "enforced" is read as evidence, so a missing tool behind it stays
hidden, and a guard that checks how the tool is skipped makes the gap look
covered.

**What changed.** The sense review continues through every area of the
repository in round 5 (the area list is the spec owner's). Each finding names
who is misled and how (protocol section 5).

**Spec feedback.** The findings are the issues above. Related IDs: TS-02,
CT-08, ADR-30; protocol section 9.

## 2026-12-11 — a new track must pass every required check — #2327 (owner request)

**What happened.** The site track (#2287) says website issues and pull
requests carry no version milestone. pr-check, the oss-kit reusable workflow
pinned in `.github/workflows/pr-check.yml`, requires an open `vX.Y.Z`
milestone on every pull request, so every site pull request would fail it.

**Root cause.** The track was checked against the protocol, not against the
required checks. A reusable workflow cannot be bent for one repository
without an input.

**What changed.** Owner decision 2026-12-11: yutna/oss-kit#34 added the
optional input `milestone-exempt-paths`, and PR #2328 passes `site/`. A pull
request whose every file, and every renamed file's old path, is under `site/`
needs no milestone. Every other pull request keeps the rule, including the
one that adds the Pages workflow. The owner approved the guard change in both
pull requests.

**Spec feedback.** None. Related IDs: WF-03; protocol section 9.

## 2026-12-11 — a guard that re-reads a tool's config drifts from it — #2335, #2336, #1816

**What happened.** `script/ci/deploy_preflight` re-implemented Kamal's config
reading (ERB, the destination overlay, roles, hosts, `secrets_path`). Each
merged fix matched the tool less closely: a tagged host was refused (#2335), a
password-manager substitution was accepted when a later command read the key
(#2336), and `-c` was added without a caller (#1816).

**Root cause.** The guard copied a small part of Kamal's parser and kept only
the shapes its author had seen. A hand-written parser draws a finding per
shape it misses; patching each shape adds a case without closing the class
(protocol section 5).

**What changed.** The preflight reads profiles, roles, hosts, `secrets_path`
and the destination overlay through `Kamal::Configuration` and keeps only its
own invariants (the documented profiles, the deployment shape, the secret
scan). It checks every other complete `config/deploy*.yml`, so a third
profile is covered on the hook and `bin/ci` path, and classifies the whole
secret substitution instead of its first word.

**Spec feedback.** None; OPS-06 and SEC-07 already say the preflight checks
the config Kamal deploys. Related IDs: OPS-06, SEC-07, TS-07.

## 2026-12-11 — a name in a comment is not a configuration key — #1824 (spec reading)

**What happened.** The preflight reads `config/deploy.yml` through
`Kamal::Configuration`, so YAML comments are gone before
`names_secret_key_base?` scans the keys and values. A comment that mentions
`SECRET_KEY_BASE` passes, which is right: the comment configures nothing. But
09 said "neither `SECRET_KEY_BASE` nor `SECRET_KEY_BASE_DUMMY` appears" and 13
said the file "names" them, which read as any occurrence in the text.

**Root cause.** #1813 moved the check from the raw file to the rendered
profile without saying which reading the rule gained. A rule that used to
describe a text scan kept its text after the scan became structural.

**What changed.** 09 and 13 say the names count as a key or a value in the
rendered profile, never a comment. A canary pins a comment naming the key as
accepted and the existing key/value canaries stay refused.

**Spec feedback.** None; the structural reading is the one that enforces the
rule's intent. Related IDs: OPS-06, SEC-07.

## 2026-12-19 — one skip-form list for the scanners and the ratchet — #1999

**What happened.** The v0.72.0 gate audit found that `script/ci/skips` read
`script/ci/skip_forms.json` without a bare `:skip` form, so a multiline RSpec
`:skip` without an issue passed the scanner, while `script/ci/ratchet_counts.rb`
kept its own copy of the list with that form. The two scanners disagreed about
which forms exist.

**Root cause.** #1517 shared one list between the Ruby scanner and ESLint, but
the ratchet's copy was left behind; #1987 added the bare `:skip` regex to the
ratchet copy only.

**What changed.** `script/ci/skip_forms.json` is now the one list for the Ruby
scanner, ESLint and the skip-count ratchet, read through
`script/ci/skip_forms.rb`; the ratchet check copies the merge base's
`skip_forms.rb` and `skip_forms.json` beside its checker. The bare `:skip`
form is in the shared list with a canary.

**Trade-off.** The bare `:skip` form matches the symbol anywhere in test code,
not only RSpec metadata, so a symbol value such as `{ reason: :skip }` also
needs an issue reference and counts in the skip ratchet. This fails closed: a
multiline `:skip` cannot slip through, at the cost of a rare false positive
that the issue marker resolves.

**Spec feedback.** None; TS-05 already lists `:skip` as a skip form. Related
IDs: TS-05, TS-07.
