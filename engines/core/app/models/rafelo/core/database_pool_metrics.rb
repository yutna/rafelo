# frozen_string_literal: true

module Rafelo
  module Core
    # Records how long a database connection checkout took (OPS-04, BE-21).
    # `checkout` is ActiveRecord's public way to lease a connection; when the
    # pool is exhausted it blocks until a connection returns or the checkout
    # timeout expires, so the upper histogram buckets are the checkouts that
    # had to wait. The wrapper is installed once by the initializer.
    module DatabasePoolMetrics
      def checkout(*arguments)
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        super
      ensure
        seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
        Metrics.database_pool_wait(seconds)
      end

      class << self
        def install!
          return if @installed

          ActiveRecord::ConnectionAdapters::ConnectionPool.prepend(self)
          @installed = true
        end
      end
    end
  end
end
