# frozen_string_literal: true

module Rafelo
  module Core
    # Bounds a streamed upstream exchange by the request deadline without
    # interrupting the downstream sink callback (BE-16, BE-18). While the sink
    # runs (including while a stall throw unwinds out of it), the timer waits
    # instead of raising into the thread; socket I/O and all other work still
    # expire at the deadline.
    class StreamDeadline
      class Expired < Exception; end

      def initialize(seconds)
        @seconds = seconds.to_f
        @thread = Thread.current
        @mutex = Mutex.new
        @condition = ConditionVariable.new
        @sink_running = false
        @fired = false
        @cancelled = false
      end

      def run
        start_timer
        yield self
      ensure
        cancel
      end

      def sink
        enter_sink
        completed = false
        begin
          yield
          completed = true
        ensure
          leave_sink if completed
        end
      end

      private

      def start_timer
        @timer = Thread.new do
          Thread.current.report_on_exception = false
          @mutex.synchronize do
            wait_until_deadline
            unless @cancelled
              @fired = true
              @condition.wait(@mutex) until @cancelled || !@sink_running
              @thread.raise(Expired) unless @cancelled
            end
          end
        end
      end

      def wait_until_deadline
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + @seconds
        loop do
          remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
          break if @cancelled || remaining <= 0

          @condition.wait(@mutex, remaining)
        end
      end

      def enter_sink
        @mutex.synchronize do
          raise Expired if @fired

          @sink_running = true
        end
      end

      def leave_sink
        @mutex.synchronize do
          @sink_running = false
          @condition.broadcast
        end
      end

      def cancel
        @mutex.synchronize do
          @cancelled = true
          @condition.broadcast
        end
        @timer&.join
      end
    end
  end
end
