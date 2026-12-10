#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$root"
script_dir="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=state.sh
. "$script_dir/state.sh"
state="$(supervisor_state)"
repository="yutna/rafelo"

fail() { echo "final_audit: $*" >&2; exit 1; }

test "$(git branch --show-current)" = "main" || fail "not on main: $(git branch --show-current)"
git diff --quiet || fail "working tree has unstaged changes"
git diff --cached --quiet || fail "working tree has staged changes"
test -z "$(git status --porcelain)" || fail "working tree is dirty"
timeout 60 git fetch --tags --quiet origin || fail "git fetch failed"
timeout 30 gh auth status >/dev/null 2>&1 || fail "gh is not authenticated"

# Milestone 46 was never created; 45 is v0.44.0 and 47 is Section 9 tracking.
for n in $(seq 24 45) $(seq 47 67); do
  state_json="$(timeout 30 gh api "repos/$repository/milestones/$n" --jq '[.state,(.open_issues|tostring)] | @tsv')"
  test "$state_json" = $'closed\t0' || fail "milestone $n is not closed with zero open issues: $state_json"
done

for minor in $(seq 23 64); do
  version="0.$minor.0"
  timeout 30 gh release view "v$version" -R "$repository" >/dev/null 2>&1 || fail "release v$version is missing"
done

# Rounds 3 and 4 (protocol section 9): VERSION follows the latest release, no
# version milestone stays open, and the round's plan is cleared.
latest="$(timeout 30 gh release view -R "$repository" --json tagName --jq .tagName)" || fail "could not read the latest release"
latest_version="${latest#v}"
test "$(cat VERSION)" = "$latest_version" || fail "VERSION is not $latest_version (the latest release)"
test -d "spec/fixtures/formats/v$latest_version" || fail "formats fixture v$latest_version is missing"
open_versions="$(timeout 30 gh api "repos/$repository/milestones?state=open&per_page=100" --jq '.[] | select(.title | test("^v[0-9]")) | .title' | tr '\n' ' ')" || fail "could not list open milestones"
test -z "${open_versions// /}" || fail "version milestones are still open: $open_versions"
unblocked="$(timeout 60 gh issue list -R "$repository" --state open --limit 1000 --json number,labels \
  --jq '.[] | select((.labels | map(.name) | index("blocked")) | not) | .number')" || fail "could not list open issues"
# The round-4 plan is the issues open at the round-4 start, numbered below
# #1787. It contains the round-3 plan (below #1098, #1202).
leftover="$(printf '%s\n' "$unblocked" | awk '/^[0-9]+$/ && $1 < 1787 && $1 != 611' | tr '\n' ' ')"
test -z "${leftover// /}" || fail "round-4 plan issues that are not blocked remain: $leftover"

# Round 5 (protocol section 9, #2266): at most 5 plan issues stay open, not
# counting `dependencies` issues, each in Backlog; only #614 and #611 are left
# out, so an issue labelled "blocked" in round 5 counts. The two most recent
# gates count 0 new findings from the spec or this repository's code.
round5_open="$(timeout 60 gh issue list -R "$repository" --state open --limit 1000 --json number,labels,milestone \
  --jq '.[] | select(.number != 611 and .number != 614) | select((.labels | map(.name) | (index("dependencies") or index("site"))) | not) | "\(.number) \(.milestone.title // "none")"')" || fail "could not list the round-5 plan issues"
round5_count="$(printf '%s\n' "$round5_open" | awk 'NF' | wc -l | tr -d ' ')"
test "$round5_count" -le 5 || fail "more than 5 round-5 plan issues remain open ($round5_count)"
outside_backlog="$(printf '%s\n' "$round5_open" | awk 'NF && $2 != "Backlog" { printf "#%s ", $1 }')"
test -z "$outside_backlog" || fail "round-5 plan issues left open outside Backlog: $outside_backlog"
gates="$(timeout 30 gh issue list -R "$repository" --state closed --limit 2 --search 'audit: feature gate in:title sort:created-desc' --json number --jq '.[].number')" || fail "could not list the gate issues"
test "$(printf '%s\n' "$gates" | awk 'NF' | wc -l | tr -d ' ')" = "2" || fail "fewer than two closed gate issues"
for gate in $gates; do
  body="$(timeout 30 gh issue view "$gate" -R "$repository" --json body --jq .body)" || fail "could not read gate #$gate"
  count="$(printf '%s\n' "$body" | sed -n "s/^.*New findings from the spec or this repository's code: \([0-9][0-9]*\).*$/\1/p" | tail -n 1)"
  test "$count" = "0" || fail "gate #$gate counts ${count:-no line for the} new findings from the spec or this repository's code"
done

open_gates="$(timeout 30 gh issue list -R "$repository" --state open --limit 100 --search 'audit: feature gate in:title' --json number --jq length)"
test "$open_gates" = "0" || fail "an audit gate issue is still open"
approved_high="$(ruby -ryaml -rdate -e '
  path = "config/audit_exceptions.yml"
  exit 0 unless File.file?(path)
  entries = (YAML.safe_load_file(path, aliases: false) || {})["exceptions"] || []
  entries.each do |entry|
    next unless entry["expires_on"].is_a?(String)
    next if Date.iso8601(entry["expires_on"]) < Date.today
    match = entry["issue"].to_s.match(/issues\/(\d+)|#(\d+)/)
    puts(match[1] || match[2]) if match
  end
' | tr '\n' ' ')" || fail "could not read the approved audit-exception issues"
open_high="$(timeout 30 gh issue list -R "$repository" --state open --limit 100 --label 'priority: high' --json number --jq '.[].number')"
for issue in $open_high; do
  case " $approved_high " in
    *" $issue "*) ;;
    *) fail "open priority:high issue #$issue is not named by an unexpired audit exception" ;;
  esac
done
test -z "$(grep -R "deferred_paths" config script/ci script/docs 2>/dev/null || true)" || fail "deferred_paths remains"

ruby -ryaml -rdate -e '
  path = "config/audit_exceptions.yml"
  exit 0 unless File.file?(path)
  entries = (YAML.safe_load_file(path, aliases: false) || {})["exceptions"] || []
  entries.each do |entry|
    raise "exception without an expiry" unless entry["expires_on"].is_a?(String)
    raise "exception expired" if Date.iso8601(entry["expires_on"]) < Date.today
    raise "exception without an issue" unless entry["issue"].to_s.match?(/issues\/\d+|#\d+/)
  end
' || fail "an audit exception is expired or incomplete"

push_conclusion=""
for _ in 1 2 3 4 5; do
  push_conclusion="$(timeout 30 gh run list -R "$repository" --workflow CI --branch main --event push --limit 1 --json conclusion --jq '.[0].conclusion // "missing"')"
  [ "$push_conclusion" != "missing" ] && break
  sleep 30
done
test "$push_conclusion" = "success" || fail "the last push CI on main is $push_conclusion"
scheduled_conclusion=""
for _ in 1 2 3 4 5; do
  scheduled_conclusion="$(timeout 30 gh run list -R "$repository" --workflow CI --branch main --event schedule --limit 1 --json conclusion --jq '.[0].conclusion // "missing"')"
  [ "$scheduled_conclusion" != "missing" ] && break
  sleep 30
done
test "$scheduled_conclusion" = "success" || fail "the last scheduled CI on main is $scheduled_conclusion"

trials_commit="$(git log -1 --format=%ct -- docs/development/ai-workflow-trials.md 2>/dev/null || echo 0)"
ai_commit="$(git log -1 --format=%ct -- .opencode AGENTS.md docs/opencode.md engines/core/lib/generators template 'engines/*/AGENTS.md' 2>/dev/null || echo 0)"
test "$trials_commit" -ge "$ai_commit" || fail "the trials record is older than an AI file or generator change"

timeout 3600 bin/ci >"$state/final-ci.log" 2>&1 || fail "bin/ci is not green"

test -f "$state/DONE" || fail "DONE sentinel is missing"
echo "final_audit: PASS"
