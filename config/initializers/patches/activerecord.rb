# frozen_string_literal: true

# Why: OPS-04 must show how often and how long a database checkout waited
# (BE-21), and ActiveRecord emits no notification for a pool checkout. The
# wrapper measures ActiveRecord's public `ConnectionPool#checkout`; a
# checkout that blocked on an exhausted pool lands in the upper histogram
# buckets. The module only records metrics, so it changes no behaviour.
# Upstream: https://github.com/rails/rails
module Rafelo
  module Core
    module DatabasePoolMetrics
      def checkout(*arguments)
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        super
      ensure
        seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
        Metrics.database_pool_wait(seconds)
      end
    end
  end
end

ActiveRecord::ConnectionAdapters::ConnectionPool.prepend(Rafelo::Core::DatabasePoolMetrics)
