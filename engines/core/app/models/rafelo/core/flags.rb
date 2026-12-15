# frozen_string_literal: true

module Rafelo
  module Core
    class Flags
      def self.load(raw)
        raw.to_h.deep_symbolize_keys.freeze
      end

      def self.current
        configured = Rails.application.config.x.flags
        return configured unless Rails.env.local? && Rails.application.config.x.e2e_smoke == true

        module_flags = Modules.all.filter_map { |entry| [ entry.flag.to_sym, true ] if entry.flag }.to_h
        configured.merge(module_flags)
      end

      def self.enabled?(name)
        current.fetch(name.to_sym, false)
      end
    end
  end
end
