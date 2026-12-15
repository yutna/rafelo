# Ruleset exports

`main.json` and `release_tags.json` are the template payload, also shipped
from `template/.github/rulesets/`; the template additionally ships
`main-full.json` (code-owner review and merge queue). An adopter's owner
applies one branch arrangement.

This repository does not apply the five-check export as its own arrangement.
Its active ruleset keeps a three-check fallback (`ci-ok`, `pr-check / check`,
and `guards`); it adds no approvals and no merge queue, so the ready pull
request's `gate` run is the only full `bin/ci` and `ci-ok` reads the live draft
state to refuse a skipped gate on a ready pull request (owner decision; #347
and #353 are superseded). The `guards` check runs `script/ci/workflow_policy`,
so dropping the aggregator invariant blocks the merge. `release_tags.json`
allows the GitHub Actions integration (actor id `15368`) to create release
tags; verify that ID against the installation before applying the ruleset in
an adopted app.
