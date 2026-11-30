# frozen_string_literal: true

module Rafelo
  module Core
    # Process-local metrics built from the same notifications as the logs
    # (OPS-04). Labels are allow-listed and never include viewer data.
    #
    # The mutex guards only the in-memory snapshot: recording and reading a
    # Snapshot are the critical sections; rendering and the database health
    # queries run outside it (OOP-02).
    class Metrics
      BUCKETS = [ 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5, 5.0, 10.0 ].freeze
      # Checkout waits are short when the pool has room and bounded by the
      # request deadline (BE-16) or the checkout timeout when it does not.
      POOL_WAIT_BUCKETS = [ 0.001, 0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5, 5.0 ].freeze
      CSP_DIRECTIVES = %w[
        base-uri child-src connect-src default-src font-src form-action frame-ancestors
        frame-src img-src manifest-src media-src object-src prefetch-src report-to
        report-uri require-trusted-types-for sandbox script-src script-src-attr
        script-src-elem style-src style-src-attr style-src-elem trusted-types
        upgrade-insecure-requests worker-src
      ].freeze
      CSP_ORIGINS = %w[inline eval self data: blob: about: javascript: unknown].freeze

      # A plain copy of the in-memory counters, taken under the mutex. The
      # renderer never reads the live ivars.
      Snapshot = Data.define(
        :requests, :durations, :upstream_calls, :upstream_time, :upstream_pool_waits,
        :database_pool_wait, :circuits, :counters
      )

      # The Prometheus text format helpers, shared by the renderer and the
      # database health series.
      module Format
        module_function

        def metric(name, labels, value)
          rendered = labels.map { |key, label| "#{key}=\"#{escape(label)}\"" }.join(",")
          suffix = rendered.empty? ? name : "#{name}{#{rendered}}"
          "#{suffix} #{value}"
        end

        def escape(value)
          value.to_s
            .gsub("\\") { "\\\\" }
            .gsub('"') { '\\"' }
            .gsub("\n") { "\\n" }
            .gsub(/[\x00-\x1f\x7f]/, "")
        end
      end

      # Renders one Snapshot. Pure: no mutex, no database.
      class Renderer
        def initialize(snapshot)
          @snapshot = snapshot
        end

        def lines
          request_lines + upstream_lines + pool_wait_lines + counter_lines + circuit_lines
        end

        private

        def request_lines
          lines = []
          @snapshot.requests.each do |labels, count|
            lines << Format.metric("rafelo_requests_total", labels, count)
          end
          @snapshot.durations.each do |labels, data|
            lines << Format.metric("rafelo_request_duration_seconds_count", labels, data[:requests])
            lines << Format.metric("rafelo_request_duration_seconds_sum", labels, data[:sum].round(6))
            data[:buckets].each do |bucket, count|
              le = bucket == Float::INFINITY ? "+Inf" : bucket.to_s
              lines << Format.metric("rafelo_request_duration_seconds_bucket", labels.merge(le: le), count)
            end
          end
          lines
        end

        def upstream_lines
          @snapshot.upstream_calls.map do |labels, count|
            Format.metric("rafelo_upstream_calls_total", labels, count)
          end + @snapshot.upstream_time.map do |labels, seconds|
            Format.metric("rafelo_upstream_duration_seconds_sum", labels, seconds.round(6))
          end
        end

        def pool_wait_lines
          histogram_lines("rafelo_upstream_pool_wait_seconds", @snapshot.upstream_pool_waits) +
            histogram_lines("rafelo_db_pool_checkout_seconds", { {} => @snapshot.database_pool_wait })
        end

        # One Prometheus histogram: count, sum, and one cumulative bucket per
        # boundary. The upper buckets are the checkouts that had to wait.
        def histogram_lines(name, histograms)
          histograms.flat_map do |labels, data|
            [
              Format.metric("#{name}_count", labels, data[:count]),
              Format.metric("#{name}_sum", labels, data[:sum].round(6)),
              *data[:buckets].map do |bucket, count|
                le = bucket == Float::INFINITY ? "+Inf" : bucket.to_s
                Format.metric("#{name}_bucket", labels.merge(le: le), count)
              end
            ]
          end
        end

        def counter_lines
          @snapshot.counters.map { |(name, labels), count| Format.metric(name, labels, count) }
        end

        def circuit_lines
          @snapshot.circuits.map do |(upstream, gateway), state|
            Format.metric("rafelo_circuit_state", { upstream: upstream, gateway: gateway, state: state }, 1)
          end
        end
      end

      # The database, queue, and table health series. Each query is best
      # effort: a scrape never fails because one of them did.
      class Health
        def lines
          pool_lines + queue_lines + table_health_lines
        end

        private

        def pool_lines
          return [] unless defined?(ActiveRecord::Base) && ActiveRecord::Base.connected?

          stat = ActiveRecord::Base.connection_pool.stat
          [
            Format.metric("rafelo_db_pool_size", {}, stat.fetch(:size)),
            Format.metric("rafelo_db_pool_busy", {}, stat.fetch(:busy)),
            Format.metric("rafelo_db_pool_waiting", {}, stat.fetch(:waiting))
          ]
        rescue StandardError
          []
        end

        def queue_lines
          return [] unless defined?(SolidQueue::ReadyExecution) && ActiveRecord::Base.connected?

          ready = SolidQueue::ReadyExecution
          oldest = ready.minimum(:created_at)
          latency = oldest ? (Time.current - oldest).round(3) : 0
          [
            Format.metric("rafelo_jobs_ready", {}, ready.count),
            Format.metric("rafelo_jobs_ready_latency_seconds", {}, latency)
          ]
        rescue StandardError
          []
        end

        def table_health_lines
          return [] unless defined?(ActiveRecord::Base) && ActiveRecord::Base.connected?

          rows = ActiveRecord::Base.connection.select_all(<<~SQL)
            SELECT relname, n_dead_tup, n_live_tup, n_tup_hot_upd, n_tup_upd
            FROM pg_stat_user_tables
            WHERE relname IN ('core_sessions', 'core_idempotency_keys', 'solid_queue_jobs')
          SQL
          rows.flat_map do |row|
            live = row["n_live_tup"].to_i + row["n_dead_tup"].to_i
            dead_ratio = live.zero? ? 0.0 : row["n_dead_tup"].to_f / live
            updates = row["n_tup_upd"].to_i
            hot_updates = row["n_tup_hot_upd"].to_i
            hot_ratio = updates.zero? ? 0.0 : hot_updates.to_f / [ updates, hot_updates ].max
            [
              Format.metric("rafelo_db_dead_tuple_ratio", { table: row["relname"] }, dead_ratio.round(4)),
              Format.metric("rafelo_db_dead_tuples", { table: row["relname"] }, row["n_dead_tup"].to_i),
              Format.metric("rafelo_db_hot_update_ratio", { table: row["relname"] }, hot_ratio.round(4)),
              Format.metric("rafelo_db_updates_total", { table: row["relname"] }, updates)
            ]
          end
        rescue StandardError
          []
        end
      end

      class << self
        def install!
          return if @installed

          ActiveSupport::Notifications.subscribe("process_action.action_controller") do |_, _, _, _, payload|
            record_request(
              controller: payload[:controller].to_s,
              action: payload[:action].to_s,
              status: payload[:status].to_i,
              seconds: payload[:duration].to_f / 1_000.0
            )
          end
          ActiveSupport::Notifications.subscribe("upstream.call") do |_, started, finished, _, payload|
            record_upstream(payload[:name].to_s, (finished - started), gateway: payload[:gateway])
          end
          ActiveSupport::Notifications.subscribe("enqueue.active_job") do |_, _, _, _, payload|
            increment("rafelo_jobs_enqueued_total", { job: payload[:job].class.name })
          end
          ActiveSupport::Notifications.subscribe("perform.active_job") do |_, _, _, _, payload|
            error = payload[:exception_object]
            increment("rafelo_jobs_failed_total", { job: payload[:job].class.name }) if error
          end
          @installed = true
        end

        def reset!
          mutex.synchronize do
            @requests = Hash.new(0)
            @durations = Hash.new { |hash, key| hash[key] = duration_histogram }
            @upstream_calls = Hash.new(0)
            @upstream_time = Hash.new(0.0)
            @upstream_pool_waits = Hash.new { |hash, key| hash[key] = histogram }
            @database_pool_wait = histogram
            @circuits = {}
            @counters = Hash.new(0)
          end
        end

        def record_request(controller:, action:, status:, seconds:)
          mutex.synchronize do
            labels = { controller: controller, action: action, status: status.to_s }
            @requests[labels] += 1
            duration = (@durations[labels] ||= { requests: 0, sum: 0.0, buckets: Hash.new(0) })
            duration[:requests] += 1
            duration[:sum] += seconds
            BUCKETS.each { |bucket| duration[:buckets][bucket] += 1 if seconds <= bucket }
            duration[:buckets][Float::INFINITY] += 1
          end
        end

        def record_upstream(name, seconds, gateway: nil)
          return if name.empty?

          labels = { upstream: name.to_s }
          labels[:gateway] = gateway.to_s if gateway.present?
          mutex.synchronize do
            @upstream_calls[labels] += 1
            @upstream_time[labels] += seconds
          end
        end

        # A pool wait is local contention (BE-21), not an upstream fault; the
        # series keeps the two distinguishable (OPS-04).
        def upstream_pool_wait(name, seconds)
          return if name.to_s.empty?

          labels = { upstream: name.to_s }
          mutex.synchronize { observe(@upstream_pool_waits[labels], seconds.to_f) }
        end

        # How often and how long a database checkout had to wait (OPS-04,
        # BE-21). Every checkout is observed; the upper buckets are the ones
        # that blocked on an exhausted pool.
        def database_pool_wait(seconds)
          mutex.synchronize { observe(@database_pool_wait, seconds.to_f) }
        end

        def record_upstream_error(name, code, gateway: nil)
          labels = { upstream: name.to_s, code: code.to_s }
          labels[:gateway] = gateway.to_s if gateway.present?
          increment("rafelo_upstream_errors_total", labels)
        end

        def circuit_state(name, gateway, state)
          mutex.synchronize do
            @circuits[[ name.to_s, gateway.to_s ]] = state.to_s
          end
        end

        def circuit_open(name, gateway)
          increment("rafelo_circuit_open_total", { upstream: name.to_s, gateway: gateway.to_s })
        end

        def bulkhead_refused(name)
          increment("rafelo_bulkhead_refused_total", { upstream: name.to_s })
        end

        def csp_report(directive:, blocked_origin:)
          increment("rafelo_csp_reports_total", {
            directive: csp_directive(directive),
            blocked_origin: csp_origin(blocked_origin)
          })
        end

        def record_error(code)
          increment("rafelo_errors_total", { code: code.to_s })
        end

        def token_refresh(success:)
          increment(success ? "rafelo_token_refreshes_total" : "rafelo_token_refresh_failures_total")
        end

        def grants_dropped(count)
          increment("rafelo_grants_dropped_total", {}, count)
        end

        def increment(name, labels = {}, by = 1)
          mutex.synchronize { @counters[[ name, labels.sort.to_h ]] += by }
        end

        # The only reader of the live ivars. The mutex is held for the copy,
        # never for rendering or a database query.
        def snapshot
          mutex.synchronize do
            Snapshot.new(
              requests: @requests.dup,
              durations: @durations.transform_values do |data|
                { requests: data[:requests], sum: data[:sum], buckets: data[:buckets].dup }
              end,
              upstream_calls: @upstream_calls.dup,
              upstream_time: @upstream_time.dup,
              upstream_pool_waits: @upstream_pool_waits.transform_values { |data| copy_histogram(data) },
              database_pool_wait: copy_histogram(@database_pool_wait),
              circuits: @circuits.dup,
              counters: @counters.dup
            )
          end
        end

        def text
          lines = Renderer.new(snapshot).lines
          lines.concat(process_lines)
          lines.concat(Health.new.lines)
          lines.join("\n") + "\n"
        end

        private

        def process_lines
          identity = ProcessIdentity.to_h
          [
            Format.metric(
              "rafelo_process_info",
              { host: identity[:host], pid: identity[:pid], role: identity[:role] },
              1
            )
          ]
        end

        def histogram
          { count: 0, sum: 0.0, buckets: bucket_counts(POOL_WAIT_BUCKETS) }
        end

        def duration_histogram
          { requests: 0, sum: 0.0, buckets: bucket_counts(BUCKETS) }
        end

        # Every boundary exists from the start, so a scrape has one series per
        # `le` label even before the first sample (histogram_quantile needs
        # the full set).
        def bucket_counts(boundaries)
          boundaries.to_h { |bucket| [ bucket, 0 ] }.merge(Float::INFINITY => 0)
        end

        def observe(data, seconds)
          data[:count] += 1
          data[:sum] += seconds
          POOL_WAIT_BUCKETS.each { |bucket| data[:buckets][bucket] += 1 if seconds <= bucket }
          data[:buckets][Float::INFINITY] += 1
        end

        def copy_histogram(data)
          { count: data[:count], sum: data[:sum], buckets: data[:buckets].dup }
        end

        def csp_directive(value)
          name = value.to_s.downcase.split.first.to_s
          CSP_DIRECTIVES.include?(name) ? name : "other"
        end

        def csp_origin(value)
          value = value.to_s.downcase
          return value if CSP_ORIGINS.include?(value)
          return "external" if value.start_with?("http://", "https://")

          "other"
        end

        def mutex
          @mutex ||= Mutex.new
        end
      end

      reset!
    end
  end
end
