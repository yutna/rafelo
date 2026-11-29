# frozen_string_literal: true

module Rafelo
  module Core
    class CallBudget
      # The closed set of call kinds (BE-16). A page call and a sign-in share
      # the page counter; a mid-action refresh has its own.
      KINDS = %i[page auth refresh].freeze

      attr_reader :deadline

      def self.default(deadline: nil)
        budgets = Rails.application.config.x.budgets
        new(budgets.upstream_calls, deadline: deadline, refresh_limits: budgets.refresh_calls)
      end

      def self.job(deadline:)
        budgets = Rails.application.config.x.budgets
        new(budgets.job_calls, deadline: deadline, refresh_limits: budgets.refresh_calls)
      end

      # A budget always carries a deadline. The kernel's callers pass the
      # request or job deadline; a v0.23.0 app-owned controller builds
      # `CallBudget.new(api: 3)` without one, so that legacy call gets a fresh
      # request deadline, the same fallback AuthGateway carries for the upgrade
      # path (#455).
      def initialize(limits = {}, deadline: nil, refresh_limits: nil, **extra)
        @limits = limits.merge(extra).transform_keys(&:to_sym)
        @refresh_limits = (refresh_limits || @limits).transform_keys(&:to_sym)
        @counts = Hash.new(0)
        @refresh_counts = Hash.new(0)
        @mutex = Mutex.new
        @deadline = deadline ||
                    RequestDeadline.new(Rails.application.config.x.requests.upstream_deadline_seconds)
      end

      def consume!(upstream, kind: :page)
        enforce_deadline!
        name = upstream.to_sym
        limit = limit_for(name, kind)
        counts = counts_for(kind)
        @mutex.synchronize do
          raise ApplicationError.new("request.throttled") if counts[name] >= limit

          counts[name] += 1
        end
      end

      def count(upstream, kind: :page)
        counts = counts_for(kind)
        @mutex.synchronize { counts[upstream.to_sym] }
      end

      def remaining
        return @deadline.remaining if @deadline.respond_to?(:remaining)

        [ @deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC), 0 ].max
      end

      def expired?
        return @deadline.expired? if @deadline.respond_to?(:expired?)

        remaining <= 0
      end

      private

      def enforce_deadline!
        raise ApplicationError.new("upstream.timeout") if expired?
      end

      def counts_for(kind)
        case kind.to_sym
        when :page, :auth then @counts
        when :refresh then @refresh_counts
        else raise ArgumentError, "unknown call budget kind #{kind.inspect}; expected page, auth, or refresh"
        end
      end

      def limit_for(name, kind)
        case kind.to_sym
        when :page, :auth
          @limits.fetch(name) { raise ArgumentError, "no call budget for upstream #{name}" }
        when :refresh
          @refresh_limits.fetch(name) { raise ArgumentError, "no refresh budget for upstream #{name}" }
        else
          raise ArgumentError, "unknown call budget kind #{kind.inspect}; expected page, auth, or refresh"
        end
      end
    end
  end
end
