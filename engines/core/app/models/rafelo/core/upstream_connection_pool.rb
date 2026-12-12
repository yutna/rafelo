# frozen_string_literal: true

module Rafelo
  module Core
    # One bounded pool of persistent connections per named upstream for the
    # process (BE-05, BE-21). A call borrows one Faraday connection for that
    # call and returns it afterwards, so its Net::HTTP::Persistent socket is
    # reused across calls and never used by two threads at once; a download
    # holds one for the stream. The pool hands back the connection just
    # returned first, so one client's sequential calls reuse one socket. A
    # call that did not finish normally closes its connection instead, so an
    # unread body can never become the next call's response (BE-05).
    #
    # `UpstreamClient` supplies the factory, so only that class names Faraday
    # (ARCH-01).
    #
    # The size is the smaller of the process capacity and the upstream's
    # bulkhead (`max_concurrent_calls`). The capacity counts every borrower in
    # one process: the Puma threads, the executor's parallel calls, and the
    # download streams (BE-21). Waiting for a connection is bounded by the
    # request deadline (BE-16).
    class UpstreamConnectionPool
      MUTEX = Mutex.new

      class << self
        def for(name, config, &factory)
          size = size_for(config)
          key = [ name.to_sym, config.base_url, config.open_timeout, config.read_timeout,
                  config.write_timeout, size ]
          MUTEX.synchronize do
            pools[key] ||= new(size: size, name: name, &factory)
          end
        end

        def size_for(config)
          [ process_capacity, config.max_concurrent_calls ].min
        end

        private

        def pools
          @pools ||= {}
        end

        # Puma threads, the executor's parallel calls, and the download streams
        # can each hold a connection at the same time in one process (BE-21).
        def process_capacity
          puma_threads + executor_size + download_cap
        end

        def puma_threads
          threads = Rails.application.config.x.puma_threads
          unless threads.is_a?(Integer) && threads.positive?
            raise "upstream connection pool: puma_threads is not configured"
          end

          threads
        end

        def executor_size
          Rails.application.config.x.executor.size
        end

        def download_cap
          Rails.application.config.x.downloads.max_concurrent
        end
      end

      def initialize(size:, name: nil, &factory)
        @size = size
        @name = name
        @factory = factory
        @available = Array.new(size) { factory.call }
        @mutex = Mutex.new
        @condition = ConditionVariable.new
      end

      attr_reader :size

      def with(deadline:)
        connection, waited = borrow(deadline)
        Metrics.upstream_pool_wait(@name, waited) if @name && waited.positive?
        completed = false
        begin
          result = yield connection
          completed = true
          result
        ensure
          completed ? release(connection) : replace(connection)
        end
      end

      private

      def borrow(deadline)
        waited = 0.0
        @mutex.synchronize do
          loop do
            return [ @available.pop, waited ] unless @available.empty?

            remaining = deadline.remaining
            raise ApplicationError.new("upstream.timeout") if remaining <= 0

            started = clock
            @condition.wait(@mutex, remaining)
            waited += clock - started
          end
        end
      end

      def release(connection)
        @mutex.synchronize do
          @available.push(connection)
          @condition.signal
        end
      end

      # A connection whose call did not finish normally can still hold an
      # unread body. Handing it back would let the next call read that body as
      # its own response, so close it and put a fresh connection from the
      # factory in its place; the pool keeps its size (BE-05).
      def replace(connection)
        close(connection)
        fresh = @factory.call
        @mutex.synchronize do
          @available.push(fresh)
          @condition.signal
        end
      end

      def close(connection)
        connection.close
      rescue StandardError
        nil
      end

      def clock
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end
  end
end
