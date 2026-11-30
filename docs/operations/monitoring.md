# Monitoring

`/core/metrics` is the Prometheus scrape endpoint for OPS-04. It answers only
on the internal network: core returns `404` to the public edge, and a
forwarded address that does not resolve to a client fails closed. The
monitoring system scrapes every process and aggregates the series; the app
pushes nothing to a second store (ARCH-13).

The template does not ship a monitoring service (#886). `config/monitoring/`
holds starter definitions for the adopter's own Prometheus and Grafana:

- `alerts.yml` — the alerting rules, loaded through Prometheus `rule_files`;
- `targets.yml` — the app's stated targets, repeated in the expressions
  because a rule file cannot template a value;
- `dashboard.json` — a Grafana dashboard over every series below, imported
  with the Prometheus data source selected for `DS_PROMETHEUS`.

Change a threshold with the app, in `targets.yml` and the expression that
uses it, and keep this page in step.

## Scrape

```yaml
scrape_configs:
  - job_name: rafelo
    metrics_path: /core/metrics
    static_configs:
      - targets: ["10.0.0.11:3000"]
```

The job name `rafelo` is the one the scrape-missing alert uses. Scrape every
Puma and Solid Queue process: the series are process-local, and the
`instance` label Prometheus adds keeps them apart. `rafelo_process_info`
names the host, pid, and role of each process.

The endpoint keeps its per-IP throttle (12 requests a minute, BE-12), so a
scrape interval below five seconds is not useful.

## Targets

| Target                           | Value | Used by                    |
| -------------------------------- | ----- | -------------------------- |
| p95 request latency              | 500ms | `RafeloRequestP95Latency`  |
| Upstream error ratio             | 5%    | `RafeloUpstreamErrorRatio` |
| Token refresh failure ratio      | 20%   | `RafeloTokenRefreshFailures` |
| Pool wait p95 (upstream or database) | 50ms | `RafeloUpstreamPoolWait`, `RafeloDatabasePoolWait` |
| Jobs ready                       | 100   | `RafeloJobBacklog`         |
| Oldest ready job                 | 60s   | `RafeloJobBacklog`         |
| Dead tuple ratio                 | 20%   | `RafeloDeadTupleRatio`     |
| HOT update ratio                 | 90%   | `RafeloHotUpdateRatio`     |

The table gate (`1000` updates or dead tuples) keeps a ratio computed over a
nearly empty table from alerting.

## Series

Every label is on the OPS-01 allow-list. A series is process-local; the
monitoring system aggregates it.

| Series                                                         | Type      | Labels                     | Meaning |
| -------------------------------------------------------------- | --------- | -------------------------- | ------- |
| `rafelo_requests_total`                                        | counter   | controller, action, status | Requests finished |
| `rafelo_request_duration_seconds_count`, `_sum`, `_bucket`     | histogram | controller, action, status, le | Request latency, for p50/p95/p99 |
| `rafelo_errors_total`                                          | counter   | code                       | Errors by catalog code |
| `rafelo_upstream_calls_total`                                  | counter   | upstream, gateway          | Upstream calls |
| `rafelo_upstream_duration_seconds_sum`                         | counter   | upstream, gateway          | Total upstream time; divide by `rafelo_upstream_calls_total` for the average |
| `rafelo_upstream_errors_total`                                 | counter   | upstream, gateway, code    | Upstream failures by catalog code |
| `rafelo_circuit_state`                                         | gauge     | upstream, gateway, state   | `1` for the current Stoplight colour |
| `rafelo_circuit_open_total`                                    | counter   | upstream, gateway          | Transitions to red |
| `rafelo_bulkhead_refused_total`                                | counter   | upstream                   | Calls refused by the bulkhead (BE-05) |
| `rafelo_upstream_pool_wait_seconds_count`, `_sum`, `_bucket`   | histogram | upstream, le               | Upstream connection checkout waits (BE-21) |
| `rafelo_db_pool_checkout_seconds_count`, `_sum`, `_bucket`     | histogram | le                         | Database connection checkout waits (BE-21) |
| `rafelo_db_pool_size`, `rafelo_db_pool_busy`, `rafelo_db_pool_waiting` | gauge | —                    | The database pool right now |
| `rafelo_token_refreshes_total`                                 | counter   | —                          | Successful token refreshes |
| `rafelo_token_refresh_failures_total`                          | counter   | —                          | Failed token refreshes |
| `rafelo_grants_dropped_total`                                  | counter   | —                          | Malformed grants `PermissionSet` dropped (BE-03) |
| `rafelo_csp_reports_total`                                     | counter   | directive, blocked_origin  | CSP reports after the allow-list (SEC-05) |
| `rafelo_jobs_enqueued_total`                                   | counter   | job                        | Jobs enqueued |
| `rafelo_jobs_failed_total`                                     | counter   | job                        | Jobs that raised |
| `rafelo_jobs_ready`                                            | gauge     | —                          | Solid Queue ready executions |
| `rafelo_jobs_ready_latency_seconds`                            | gauge     | —                          | Age of the oldest ready execution |
| `rafelo_db_dead_tuple_ratio`                                   | gauge     | table                      | Dead tuples over live plus dead, for the busiest tables |
| `rafelo_db_dead_tuples`                                        | gauge     | table                      | Dead tuples, so the ratio is not read alone |
| `rafelo_db_hot_update_ratio`                                   | gauge     | table                      | HOT updates over updates (SEC-08) |
| `rafelo_db_updates_total`                                      | counter   | table                      | All updates, the HOT ratio's denominator |
| `rafelo_process_info`                                          | gauge     | host, pid, role            | One per scraped process |

The table series cover `core_sessions`, `core_idempotency_keys`, and
`solid_queue_jobs`.

## Alerts

Each alert links its anchor here. `page` is for a viewer-visible failure;
`ticket` is for work that can wait for the next working day.

### Metrics scrape missing

`up{job="rafelo"} == 0` for 5 minutes. The monitoring system cannot scrape a
process. Check the process is running, the target address, and whether the
caller is inside the internal network. A public caller gets `404`; this alert
is about the scraper, not the public edge.

### Upstream error ratio

More than 5% of an upstream's calls fail over 10 minutes. Open the upstream
dashboard, then the trace of a failed call. A rising ratio with a healthy
circuit is an upstream fault; with an open circuit it is the same incident.

### Circuit open

A Stoplight circuit is red for 5 minutes. Check the upstream's error ratio and
latency, and whether the upstream recovered. The breaker closes by itself
after the cool-off; do not restart the app to clear it.

### p95 request latency

Request p95 is above the app's 500 ms target over 10 minutes. Split by
controller and action, then by upstream, to see which page and which side is
slow. A slow upstream shows in `rafelo_upstream_duration_seconds_sum`; a slow
database shows in the pool waits below.

### Token refresh failures

More than 20% of token refreshes fail over 10 minutes. Viewers are being
signed out. Check the upstream's sign-in endpoints and the refresh timeout
(SEC-03); a 401 from the refresh is the upstream revoking the session.

### Upstream pool wait

The p95 wait for an upstream connection is above 50 ms over 10 minutes
(BE-21). The process has more borrowers than its per-upstream pool has
connections. Check `rafelo_bulkhead_refused_total`; a refusal is a different
limit. The pool size follows the process capacity and the upstream's
`max_concurrent_calls`; a sustained wait means the bulkhead or the host is
too small for the load.

### Database pool wait

The p95 database checkout is above 50 ms over 10 minutes. The pool is
exhausted, so requests queue on the database. Check `rafelo_db_pool_waiting`
and `rafelo_db_pool_busy`, and the BE-21 arithmetic: the connections the
roles need must fit the server's `max_connections` with headroom.

### Bulkhead refusals

The bulkhead refused calls for 10 minutes. The upstream's concurrent-call cap
is smaller than the load. Compare with the upstream's latency: if calls are
slow, the cap is doing its job; if calls are fast, the cap is too small.

### Job backlog

More than 100 ready jobs, or an oldest ready job older than 60 seconds, for
10 minutes. A growing backlog is a job that is slower or failing more often
than it is enqueued. Check `rafelo_jobs_failed_total` and the job's logs by
request id. Solid Queue shares the primary database by default; ADR-10 names
the measured load that moves it to its own database.

### Job failures

`rafelo_jobs_failed_total` rises for 15 minutes. A failure records its class
and no arguments (OPS-01). The error goes through `Rails.error` with the
request id, so the job's log line joins the request that enqueued it.

### Dead tuple ratio

More than 20% of a table's tuples are dead, with at least 1,000 dead tuples,
for 30 minutes. Vacuum is not keeping up. Check autovacuum on the table and
the write rate; a one-off bulk change recovers by itself, a sustained ratio
needs a vacuum plan.

### Hot update ratio

Fewer than 90% of updates on a table are HOT, with at least 1,000 updates,
for 30 minutes. A non-HOT update rewrites every index on the row. For
`core_sessions` this is the `fillfactor` check (SEC-08): lower it if sessions
are updated in place more often than the free space allows.

## Verification

- `bundle exec rspec spec/ops/monitoring_spec.rb` proves every series named by
  an alert or a dashboard panel is one the app emits, and every emitted
  series is on the dashboard.
- From the internal network, `curl -s http://127.0.0.1:3000/core/metrics`
  shows the series with their labels. From the public edge it answers `404`.
- `bundle exec rspec spec/core/metrics_spec.rb spec/core/database_pool_metrics_spec.rb`
  covers the histograms and the database checkout wrapper.
