# Autonomous supervisor

Install once with `./install.sh`. It adds three crontab entries (every five
minutes, at reboot, and the hourly alert check) that keep a `rafelo-supervisor` tmux
session alive. The session runs `opencode run` with `prompt.md` (the owner's
continue prompt), one fresh session per run, and repeats until the final audit
passes.

`install.sh` and `ensure.sh` add the user's tool directories to `PATH`
(`~/.opencode/bin`, the mise shims, and `~/.local/bin`), so a reboot does not
turn a missing `opencode`, Ruby, or npm into a "no progress" pause. Before a
new run, a dirty worktree from a timed-out run is committed and pushed on its
branch (or a `wip/supervisor-<timestamp>` branch), so the next run starts from
a clean `main` without losing the interrupted edit.

A non-default `SUPERVISOR_STATE` (a test) gets its own hashed tmux session and
title and only removes its own cron lines. `stop.sh` and `install.sh` never
remove the default supervisor's entries when they run against a temporary
state. The report cron also runs `ensure.sh`, so a lost five-minute entry is
recovered on the next hourly alert check.

To pause, run `./stop.sh`; it stops the session and removes the supervisor's
cron entries. Resume by removing `STOP` and `STOPPED` from the state directory
and running `./install.sh`. A run pauses only when its last non-empty line is
`OWNER DECISION NEEDED #<issue> ...` (or it writes the issue numbers to
`$RAFELO_OWNER_DECISION_FILE`) and every named issue is still open and labelled
`blocked`; it then writes `NEEDS_OWNER` and launches no further run. `ensure.sh`
deletes that file and resumes by itself once none of the named issues is still
open and blocked. A marker quoted from a protocol, a process listing, or an
earlier line is logged as `marker-ignored`; a marker naming a closed or
unblocked issue does the same. A timeout or any other non-zero exit is logged
as `outcome=aborted` and resumed with backoff, never an owner pause. Three
consecutive successful runs that change neither GitHub nor the local worktree
write `NEEDS_OWNER` with `no progress`; that pause and the state-hash
`infrastructure:` pause stay until a person handles them.

Runtime state and logs live in
`${XDG_STATE_HOME:-$HOME/.local/state}/rafelo-supervisor/` (persistent across
reboots):

- `STATE.md` — the agent's next steps
- `DONE` — written by the agent after the full plan is complete
- `STOP` — written by `stop.sh`
- `STOPPED` — written when the supervisor has stopped and removed its cron entries
- `NEEDS_OWNER` — pauses the loop; contains an issue marker, `no progress`, or an
  `infrastructure:` reason
- `supervisor.log` — every run, exit code and progress check
- `report.last` — the time of the last full report
- `report.alert` — the alert last posted, until it clears
- `push-url` — optional, written by the operator: an Uptime Kuma push monitor URL

`report.sh` runs every hour but posts to #611 only when a person should look
(owner decision 2026-12-10): a `NEEDS_OWNER`, `STOP`, `STOPPED` or `DONE`
flag, a `STUCK` run (active for more than seven hours), or no live tmux
session. A "no progress" or `infrastructure:` pause writes only `NEEDS_OWNER`
on this machine, so the alert is its only trace on GitHub. The same alert is
posted once (`report.alert` holds it); when it clears, one "resumed" comment
follows. `report.sh --always` posts the full report at any time: the current
branch and dirty count, open PRs and their checks, merged PRs since the last
report, the lowest open version milestone's open issues, open high-priority
and blocked issues, and the latest release and main CI.

When `push-url` exists, every hourly run also sends a heartbeat to it (owner
decision 2026-12-10): `status=up` while nothing is wrong, and `status=down`
with the reason on any alert. The push monitor turns a stop, or a cron that no
longer runs, into a push alert. Use the local address of the monitor (for
example `http://127.0.0.1:3001/api/push/<token>`); a query string pasted with
the URL is dropped. The URL stays on the machine, never in the repository.

The final audit independently verifies milestones 24–45 and 47–67 (46 was
never created) and releases v0.23.0–v0.64.0, the absence of gate issues, the
absence of open high-priority
issues except ones named by an unexpired audit exception, exception expiries,
the last push and scheduled CI runs, the trials record against later AI or
generator changes (including every `engines/*/AGENTS.md`), `VERSION` and its
formats fixture against the latest release, no open version milestone, no
open round-4 plan issue (numbered below #1787, except `blocked` ones and
#611; this contains the round-3 plan below #1098), the round-5 bar (#2266: at
most 5 open issues outside `dependencies`, `site`, #614 and #611, all in Backlog,
and the two most recent closed gate issues each counting 0 new findings from
the spec or this repository's code), a clean
tree on `main`, `bin/ci`, and the DONE marker before the supervisor removes its
cron entries and exits. A premature DONE is deleted and the loop continues.
