# frozen_string_literal: true

module Rafelo
  module Core
    class CallBudget
      # The closed set of call kinds (BE-16). A page call and a sign-in share
      # the page counter; a mid-action refresh has its own.
      KINDS = %i[page auth refresh].freeze

      # The one validated limits value (#1363): page (and auth) calls and
      # refresh calls, each a positive integer per declared upstream. Both
      # construction shapes and the default/job factories build this object,
      # so a typo, a string key, a non-positive limit, or a refresh that
      # silently borrows the page limit fails here instead of at the upstream.
      class Limits
        def initialize(page:, refresh:, declared:)
          @page = symbolize(page, "page")
          @refresh = symbolize(refresh, "refresh")
          validate_names!(declared)
          validate_values!(@page, "page")
          validate_values!(@refresh, "refresh")
          freeze
        end

        def fetch(name, kind)
          limits = kind == :refresh ? @refresh : @page
          limits.fetch(name) do
            label = kind == :refresh ? "refresh" : "call"
            raise ArgumentError, "no #{label} budget for upstream #{name}"
          end
        end

        private

        def symbolize(limits, label)
          mapping = limits.nil? ? {} : limits
          unless mapping.is_a?(Hash)
            raise ArgumentError,
                  "call budget #{label} limits must be a mapping, got #{mapping.inspect}"
          end

          mapping.each_with_object({}) { |(key, value), result| result[key.to_s.to_sym] = value }
        end

        def validate_names!(declared)
          unknown = (@page.keys + @refresh.keys).uniq - declared
          return if unknown.empty?

          raise ArgumentError,
                "unknown call budget upstream #{unknown.map(&:inspect).join(", ")}; " \
                "declared upstreams: #{declared.map(&:inspect).join(", ")}"
        end

        def validate_values!(limits, label)
          limits.each do |name, value|
            next if value.is_a?(Integer) && value.positive?

            raise ArgumentError,
                  "call budget #{label} limit for #{name} must be a positive integer, " \
                  "got #{value.inspect}"
          end
          limits.freeze
        end
      end

      attr_reader :deadline

      def self.default(deadline:)
        budgets = Rails.application.config.x.budgets
        new(budgets.upstream_calls, deadline: deadline, refresh_limits: budgets.refresh_calls)
      end

      def self.job(deadline:)
        budgets = Rails.application.config.x.budgets
        new(budgets.job_calls, deadline: deadline, refresh_limits: budgets.refresh_calls)
      end

      # The declared upstream names the limits are checked against. A missing
      # map is a configuration error, never an "unknown keyword" for a valid
      # name (#1355).
      def self.declared_upstreams
        upstreams = Rails.application.config.x.upstreams
        if upstreams.nil?
          raise ArgumentError,
                "config/upstreams.yml is not loaded; cannot validate call budget names"
        end

        Array(upstreams.keys).map(&:to_sym)
      end

      # One construction rule for the v0.23.0 keyword form, the positional
      # form, and the default/job factories. The positional form and the
      # factories require a deadline; only the legacy keyword form
      # (`CallBudget.new(api: 3)`, #455) gets a fresh request deadline. A
      # caller-supplied deadline is the one the budget keeps; there is no
      # writer (#1351).
      def initialize(page_limits = nil, deadline: nil, refresh_limits: nil, **limit_keywords)
        legacy = page_limits.nil? && limit_keywords.any?
        page = merge_limits(page_limits, limit_keywords)
        @limits = Limits.new(page: page, refresh: refresh_limits,
                             declared: self.class.declared_upstreams)
        @deadline = deadline_for(deadline, legacy: legacy)
        @counts = Hash.new(0)
        @refresh_counts = Hash.new(0)
        @mutex = Mutex.new
      end

      def consume!(upstream, kind: :page)
        enforce_deadline!
        name = upstream.to_sym
        normalized = normalize_kind(kind)
        counts = counts_for(normalized)
        @mutex.synchronize do
          limit = @limits.fetch(name, normalized)
          raise ApplicationError.new("request.throttled") if counts[name] >= limit

          counts[name] += 1
        end
      end

      def count(upstream, kind: :page)
        counts = counts_for(normalize_kind(kind))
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

      def merge_limits(page_limits, keywords)
        return keywords if page_limits.nil?

        unless page_limits.is_a?(Hash)
          raise ArgumentError,
                "call budget page limits must be a mapping, got #{page_limits.inspect}"
        end

        page_limits.merge(keywords)
      end

      # A budget always carries a usable deadline. The legacy keyword form gets
      # a fresh request deadline; every other shape must supply one.
      def deadline_for(value, legacy:)
        return value if value.is_a?(Numeric) || value.respond_to?(:remaining)

        if value.nil?
          return RequestDeadline.new(Rails.application.config.x.requests.upstream_deadline_seconds) if legacy

          raise ArgumentError, "missing keyword: :deadline"
        end

        raise ArgumentError,
              "call budget deadline must be a RequestDeadline or a monotonic time, " \
              "got #{value.inspect}"
      end

      def enforce_deadline!
        raise ApplicationError.new("upstream.timeout") if expired?
      end

      def counts_for(kind)
        kind == :refresh ? @refresh_counts : @counts
      end

      def normalize_kind(kind)
        name = kind.to_sym
        return name if KINDS.include?(name)

        raise ArgumentError, "unknown call budget kind #{kind.inspect}; expected page, auth, or refresh"
      end
    end
  end
end
