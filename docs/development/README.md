# Development documentation

This directory holds instructions for maintainers of the Rafelo template. It is
not copied into applications created from the template.

- [Implementation protocol](implementation-protocol.md) — the operating
  contract for the person or agent converting the template. Re-read it after a
  context compaction.
- [Spec provenance](spec-provenance.md) — where this repository's
  `docs/architecture/` specification came from.

The application template's payload lives outside this directory. Maintainer
material may mention repository settings, release steps and local tooling that
an adopted application does not receive.

## The N-1 adoption proof

`script/ci/adoption` adopts release N-1, runs both updater passes, then runs
`bin/ci` (GEN-07). The proof may do exactly what the release's upgrade note
tells an adopter to do, and nothing else (#403, owner decision 2026-11-25,
option 1). That is why the harness installs release N's updater, requests the
documented `--include` folders, runs the `--app-owned` pass, and takes release
N's app-owned `Gemfile`, `Gemfile.lock`, `.ruby-version`, and `mise.toml`
(`docs/architecture/00_README.md`, adoption step 5). `bin/kernel_update` itself
never touches those files (GEN-07); a harness copy the upgrade note does not
name is a finding.
