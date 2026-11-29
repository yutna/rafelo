# frozen_string_literal: true

module Rafelo
  module Core
    class CallBudget
      # The closed set of call kinds (BE-16). A page call and a sign-in share
      # the page counter; a mid-action refresh has its own.
      KINDS = %i[page auth refresh].freeze

      attr_reader :deadline

      # Deprecated: a v0.50.0 app-owned controller copied from the kernel's
      # `BaseController#gateway` assigned the deadline after `CallBudget.default`.
      # Kept for one release per ARCH-05; the release after v0.51.0 removes it
      # (#1351).
      def deadline=(value)
        @deadline = value
      end

      def self.default(deadline: nil)
        budgets = Rails.application.config.x.budgets
        new(budgets.upstream_calls,
            deadline: deadline || RequestDeadline.new(Rails.application.config.x.requests.upstream_deadline_seconds),
            refresh_limits: budgets.refresh_calls)
      end

      def self.job(deadline:)
        budgets = Rails.application.config.x.budgets
        new(budgets.job_calls, deadline: deadline, refresh_limits: budgets.refresh_calls)
      end

      # A budget always carries a deadline. The positional form requires one.
      # The legacy forms the kernel shipped before v0.51.0 — the v0.23.0
      # `CallBudget.new(api: 3)` and `CallBudget.default` without a deadline —
      # get a fresh request deadline, so an adopter that updates without
      # touching that file keeps working (#455, #1350).
      def initialize(limits = {}, deadline: nil, refresh_limits: nil, **limit_keywords)
        limit_keywords = declared_keywords(limit_keywords)
        if deadline.nil? && limit_keywords.empty?
          raise ArgumentError, "missing keyword: :deadline"
        end

        @limits = limits.merge(limit_keywords).transform_keys(&:to_sym)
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

      # A keyword that names no declared upstream is a typo; before #497 it
      # became a silent limit. The keyword form itself stays for the v0.23.0
      # app-owned controller's `CallBudget.new(api: 3)` (see the deadline note
      # above).
      def declared_keywords(keywords)
        return keywords if keywords.empty?

        declared = Array(Rails.application.config.x.upstreams&.keys)
        unknown = keywords.keys - declared
        return keywords if unknown.empty?

        raise ArgumentError,
              "unknown call budget keyword #{unknown.map(&:inspect).join(", ")}; " \
              "named upstreams: #{declared.map(&:inspect).join(", ")}"
      end

      def counts_for(kind)
        name = normalize_kind(kind)
        name == :refresh ? @refresh_counts : @counts
      end

      def limit_for(name, kind)
        case normalize_kind(kind)
        when :refresh
          @refresh_limits.fetch(name) { raise ArgumentError, "no refresh budget for upstream #{name}" }
        else
          @limits.fetch(name) { raise ArgumentError, "no call budget for upstream #{name}" }
        end
      end

      def normalize_kind(kind)
        name = kind.to_sym
        return name if KINDS.include?(name)

        raise ArgumentError, "unknown call budget kind #{kind.inspect}; expected page, auth, or refresh"
      end
    end
  end
end
