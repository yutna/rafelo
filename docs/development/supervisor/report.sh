#!/usr/bin/env bash
set -uo pipefail
export PATH="$HOME/.opencode/bin:$HOME/.local/share/mise/shims:$HOME/.local/bin:$PATH"

repo="yutna/rafelo"
root="$(cd "$(dirname "$0")/../../.." && pwd)"
script_dir="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=state.sh
. "$script_dir/state.sh"
state="$(supervisor_state)"
session="$(supervisor_session "$state")"
default_state="$(supervisor_default_state)"
mkdir -p "$state"
issue="${RAFELO_REPORT_ISSUE:-611}"
if [ "$state" != "$default_state" ] && [ -z "${RAFELO_REPORT_ISSUE:-}" ]; then
  echo "report: refusing to post for a non-default state without RAFELO_REPORT_ISSUE" >&2
  exit 0
fi
now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
now_epoch="$(date -u +%s)"
last="$(cat "$state/report.last" 2>/dev/null || echo 1970-01-01T00:00:00Z)"
cd "$root" || exit 1

tmux_state="not running"
tmux has-session -t "$session" 2>/dev/null && tmux_state="running"

flags="none"
for flag in NEEDS_OWNER STOP STOPPED DONE; do
  if [ -f "$state/$flag" ]; then
    flags="$flags; $flag=$(tr '\n' ' ' < "$state/$flag" | cut -c1-120)"
  fi
done

last_start="$(grep -a ' run start$' "$state/supervisor.log" 2>/dev/null | tail -1 || true)"
last_end="$(grep -a ' run end ' "$state/supervisor.log" 2>/dev/null | tail -1 || true)"
last_log="$(tail -1 "$state/supervisor.log" 2>/dev/null || true)"
start_epoch=""
end_epoch=""
[ -n "$last_start" ] && start_epoch="$(date -u -d "$(printf '%s' "$last_start" | cut -d' ' -f1)" +%s 2>/dev/null || true)"
[ -n "$last_end" ] && end_epoch="$(date -u -d "$(printf '%s' "$last_end" | cut -d' ' -f1)" +%s 2>/dev/null || true)"
if [ -n "$start_epoch" ] && { [ -z "$end_epoch" ] || [ "$start_epoch" -gt "$end_epoch" ]; } &&
   [ $((now_epoch - start_epoch)) -gt 25200 ]; then
  flags="$flags; STUCK=run started more than 7h ago"
fi

# Heartbeat to an Uptime Kuma push monitor (owner decision 2026-12-10), so a
# stop reaches the owner as a push alert and a dead cron shows as missing
# beats. $state/push-url holds the monitor's push URL on this machine (never in
# the repository); without it there is no heartbeat. Healthy sends "up";
# anything this report would alert on sends "down" with the reason.
push_file="$state/push-url"
if [ -s "$push_file" ]; then
  push_url="$(head -n 1 "$push_file")"
  push_url="${push_url%%\?*}"
  if [ "$flags" = "none" ] && [ "$tmux_state" = "running" ]; then
    push_status="up"
    push_msg="OK"
  else
    push_status="down"
    push_msg="tmux $tmux_state; flags: $flags"
  fi
  timeout 20 curl -fsS -o /dev/null -m 15 --get \
    --data-urlencode "status=$push_status" --data-urlencode "msg=$push_msg" --data-urlencode "ping=" \
    "$push_url" 2>/dev/null || printf '%s heartbeat failed\n' "$now" >&2
fi

# Post only when a person should look (owner decision 2026-12-10): a pause, a
# stop, DONE, a stuck run, or no live tmux session. A pause for "no progress"
# or an infrastructure failure writes only NEEDS_OWNER on this machine, so this
# post is its only trace on GitHub. The same alert is posted once; when it
# clears, one "resumed" comment follows. --always posts the full report even
# when nothing is wrong (a manual status check).
always=0
[ "${1:-}" = "--always" ] && always=1
alert_file="$state/report.alert"
signature=""
if [ "$flags" = "none" ] && [ "$tmux_state" = "running" ]; then
  if [ "$always" = "0" ]; then
    if [ -f "$alert_file" ]; then
      cleared="$(tr '\n' ' ' < "$alert_file" | sed 's/ *$//')"
      printf '## Supervisor resumed — %s\n\nThe alert has cleared (%s). tmux is running and no flag is set.\n' "$now" "$cleared" \
        | timeout 30 gh issue comment "$issue" -R "$repo" --body-file - >/dev/null || exit 1
      rm -f "$alert_file"
    fi
    exit 0
  fi
else
  signature="tmux $tmux_state; flags: $flags"
  if [ "$always" = "0" ] && [ "$(cat "$alert_file" 2>/dev/null)" = "$signature" ]; then
    exit 0
  fi
fi
heading="Supervisor report"
[ -n "$signature" ] && heading="Supervisor alert"

branch="$(git branch --show-current 2>/dev/null || echo unknown)"
head="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
dirty="$(git status --porcelain 2>/dev/null | wc -l | tr -d ' ')"
version="$(cat VERSION 2>/dev/null || echo unknown)"
release="$(timeout 30 gh release list -R "$repo" --limit 1 --json tagName --jq '.[0].tagName' 2>/dev/null || echo unknown)"
main_ci="$(timeout 30 gh run list -R "$repo" --workflow CI --branch main --event push --limit 1 --json conclusion --jq '.[0].conclusion // "unknown"' 2>/dev/null || echo unknown)"

milestone="$(timeout 30 gh api "repos/$repo/milestones" --paginate --jq '.[] | select(.state=="open") | .title' 2>/dev/null | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | head -1 || true)"
if [ -n "$milestone" ]; then
  issues="$(timeout 30 gh issue list -R "$repo" --milestone "$milestone" --state open --limit 100 --json number,title,labels --jq '.[] | "#\(.number) \(.title) [\(.labels|map(.name)|join(","))]"' 2>/dev/null || true)"
  [ -z "$issues" ] && issues="none"
else
  milestone="none"
  issues="none"
fi
open_prs="$(timeout 30 gh pr list -R "$repo" --state open --author yutna --limit 10 --json number,title,mergeStateStatus,isDraft --jq '.[] | "#\(.number) \(.title) [\(.mergeStateStatus), draft=\(.isDraft)]"' 2>/dev/null || true)"
[ -z "$open_prs" ] && open_prs="none"
high="$(timeout 30 gh issue list -R "$repo" --state open --label 'priority: high' --limit 50 --json number,title --jq '.[] | "#\(.number) \(.title)"' 2>/dev/null || true)"
[ -z "$high" ] && high="none"
blocked="$(timeout 30 gh issue list -R "$repo" --state open --label blocked --limit 50 --json number,title --jq '.[] | "#\(.number) \(.title)"' 2>/dev/null || true)"
[ -z "$blocked" ] && blocked="none"

if printf '%s\n' "$open_prs" | grep -q '^#'; then
  pr_number="$(printf '%s\n' "$open_prs" | head -1 | sed -E 's/^#([0-9]+).*/\1/')"
  checks="$(timeout 60 gh pr checks "$pr_number" -R "$repo" 2>/dev/null | awk -F '\t' '{print $2}' | sort | uniq -c | tr '\n' ' ' || true)"
  [ -z "$checks" ] && checks="no checks reported"
else
  checks="n/a"
fi

merged="$(timeout 30 gh pr list -R "$repo" --state merged --limit 30 --json number,title,mergedAt --jq --arg last "$last" '.[] | select(.mergedAt > $last) | "#\(.number) \(.title)"' 2>/dev/null || true)"
[ -z "$merged" ] && merged="none detected"

body="$(cat <<MD
## $heading — $now

**Supervisor:** tmux $tmux_state; flags: $flags
**Last run:** ${last_start:-unknown}
**Last end:** ${last_end:-unknown}
**Last log line:** ${last_log:-none}

**Current:** branch \`$branch\` at \`$head\`; dirty files: $dirty
**Open PR(s):**
\`\`\`
$open_prs
\`\`\`
**Checks:** $checks

**Merged since previous report:**
$merged

**Remaining $milestone issues:**
$issues

**Open high-priority:**
$high

**Blocked:**
$blocked

**Release:** latest \`$release\`; VERSION \`$version\`; last main push CI: $main_ci
MD
)"

printf '%s\n' "$body" | timeout 30 gh issue comment "$issue" -R "$repo" --body-file - >/dev/null || exit 1
printf '%s\n' "$now" > "$state/report.last"
if [ -n "$signature" ]; then
  printf '%s\n' "$signature" > "$alert_file"
fi
