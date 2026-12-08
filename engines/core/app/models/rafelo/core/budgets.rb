# frozen_string_literal: true

require "yaml"
require_relative "call_budget"

module Rafelo
  module Core
    # The runtime call budgets from config/budgets.yml (BE-16). Page calls and
    # refresh/grant calls have separate limits, so a mid-action refresh never
    # consumes a page slot. Every named upstream must have a page budget;
    # a missing one fails boot instead of becoming a silent 0/429.
    class Budgets
      def self.load(root: Rails.root)
        data = YAML.safe_load_file(root.join("config/budgets.yml"), aliases: true)
        new(data)
      end

      def initialize(data)
        @data = data.is_a?(Hash) ? data : {}
      end

      def upstream_calls
        fetch("defaults", "upstream_calls_per_request")
      end

      def refresh_calls
        fetch("defaults", "refresh_calls_per_request")
      end

      def job_calls
        fetch("jobs", "upstream_calls_per_request")
      end

      # The boot check and the request path must be one check (#2151): every
      # section is validated by `CallBudget::Limits`, the object a `CallBudget`
      # is built from, so an extra or misspelled upstream name fails at boot
      # instead of raising on every request.
      def validate!(upstreams)
        names = Array(upstreams).map(&:to_sym)
        validate_container!("defaults")
        validate_container!("jobs")
        validate_section!("defaults.upstream_calls_per_request", upstream_calls, names, :page)
        validate_section!("defaults.refresh_calls_per_request", refresh_calls, names, :refresh)
        validate_section!("jobs.upstream_calls_per_request", job_calls, names, :page)
      end

      private

      def validate_container!(section)
        value = @data.fetch(section, {})
        return if value.is_a?(Hash)

        raise "config/budgets.yml #{section} must be a mapping"
      end

      def validate_section!(label, limits, names, kind)
        unless limits.is_a?(Hash)
          raise "config/budgets.yml #{label} must be a mapping of upstream names to positive integers"
        end

        missing = names - limits.keys.map { |name| name.to_s.to_sym }
        unless missing.empty?
          raise "config/budgets.yml is missing #{label} for #{missing.join(", ")}"
        end

        CallBudget::Limits.new(
          page: kind == :page ? limits : {},
          refresh: kind == :refresh ? limits : {},
          declared: names
        )
      rescue ArgumentError => error
        raise "config/budgets.yml #{label}: #{error.message}"
      end

      def fetch(section, key)
        @data.fetch(section, {}).fetch(key, {})
      end
    end
  end
end
