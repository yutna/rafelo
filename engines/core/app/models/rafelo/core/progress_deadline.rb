# frozen_string_literal: true

module Rafelo
  module Core
    # A progress bound for stored-file streams (BE-18). The absolute cap never
    # moves; touch! records delivered progress and resets only the idle limit,
    # so a steady viewer can outlast the request deadline while a viewer that
    # stops draining still fails with DownloadStalled.
    class ProgressDeadline
      attr_reader :idle_seconds, :max_seconds

      def initialize(idle_seconds:, max_seconds:, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
        @idle_seconds = idle_seconds.to_f
        @max_seconds = max_seconds.to_f
        raise ArgumentError, "idle_seconds must be positive" unless @idle_seconds.positive?
        raise ArgumentError, "max_seconds must be positive" unless @max_seconds.positive?

        @clock = clock
        @started_at = @clock.call
        @last_progress_at = @started_at
      end

      def remaining
        now = @clock.call
        idle_left = @idle_seconds - (now - @last_progress_at)
        absolute_left = @max_seconds - (now - @started_at)
        [ idle_left, absolute_left ].min.clamp(0.0, Float::INFINITY)
      end

      def expired?
        remaining.zero?
      end

      def touch!
        @last_progress_at = @clock.call
      end
    end
  end
end
