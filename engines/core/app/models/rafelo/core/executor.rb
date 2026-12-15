# frozen_string_literal: true

require "concurrent"

module Rafelo
  module Core
    # Core's bounded concurrency primitive (BE-16). One fixed pool per process,
    # sized by executor.size and counted in the database pool (BE-21). The
    # kernel's DownloadLimiter uses the semaphore; pages fan out only through
    # #run, which wraps each task in Rails.application.executor.wrap, passes
    # the request's Current context explicitly and waits within the deadline.
    class Executor
      class << self
        # The process-wide pool, created at boot and shut down at exit.
        def default
          @default ||= begin
            pool = new(Rails.application.config.x.executor.size)
            at_exit { pool.shutdown }
            pool
          end
        end

        def semaphore(size)
          @semaphores ||= {}
          @semaphores[size] ||= Concurrent::Semaphore.new(size)
        end

        def reset_semaphores!
          @semaphores = {}
        end
      end

      attr_reader :size

      def initialize(size)
        unless size.is_a?(Integer) && size.positive?
          raise ArgumentError, "executor size must be a positive integer"
        end

        @size = size
        @pool = Concurrent::FixedThreadPool.new(size)
      end

      def post(&block)
        @pool.post(&block)
      end

      # Runs every task on the pool and returns their results in input order,
      # or raises the first task error. Waiting for a slot or a task stops at
      # the deadline's remaining monotonic time and answers upstream.timeout;
      # tasks that start after the deadline are not run.
      def run(tasks, deadline:, context:)
        tasks = tasks.to_a
        return [] if tasks.empty?
        raise ApplicationError.new("upstream.timeout") if deadline.remaining <= 0

        context = context.to_h
        results = Array.new(tasks.length)
        done = Queue.new
        tasks.each_with_index do |task, index|
          @pool.post do
            begin
              raise ApplicationError.new("upstream.timeout") if deadline.remaining <= 0

              Rails.application.executor.wrap do
                results[index] = invoke(task, context)
              end
              done << [ index, nil ]
            rescue StandardError => error
              done << [ index, error ]
            end
          end
        end

        finished = 0
        while finished < tasks.length
          remaining = deadline.remaining
          raise ApplicationError.new("upstream.timeout") if remaining <= 0

          message = wait_for(done, remaining)
          raise ApplicationError.new("upstream.timeout") if message.nil?

          _index, error = message
          raise error if error

          finished += 1
        end
        results
      end

      def shutdown
        @pool.shutdown
        @pool.wait_for_termination
      end

      private

      def invoke(task, context)
        if task.respond_to?(:lambda?) && task.lambda? && task.arity.zero?
          task.call
        else
          task.call(context)
        end
      end

      def wait_for(queue, timeout)
        if Rails.env.development?
          ActiveSupport::Dependencies.interlock.permit_concurrent_loads { queue.pop(timeout: timeout) }
        else
          queue.pop(timeout: timeout)
        end
      end
    end
  end
end
