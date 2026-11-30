# frozen_string_literal: true

module Rafelo
  module Core
    # `downloads.max_concurrent` is app-owned config/core.yml. A copy written
    # before the key existed keeps the previous default (BE-18, BE-21), and a
    # present, malformed value raises (BE-08).
    module Downloads
      DEFAULT_MAX_CONCURRENT = 2

      def self.max_concurrent(config)
        downloads = fetch(config, :downloads, "downloads")
        return DEFAULT_MAX_CONCURRENT if downloads.nil?
        unless downloads.is_a?(Hash)
          raise ArgumentError, "config/core.yml downloads must be a mapping with max_concurrent"
        end

        value = fetch(downloads, :max_concurrent, "max_concurrent")
        return DEFAULT_MAX_CONCURRENT if value.nil?
        return value if value.is_a?(Integer) && value.positive?

        raise ArgumentError, "config/core.yml downloads.max_concurrent must be a positive integer"
      end

      # The boot path parses config/core.yml as string keys (config/database.yml),
      # while Rails' config_for returns symbol keys; accept both.
      def self.fetch(config, symbol, string)
        return unless config.is_a?(Hash)

        config.key?(symbol) ? config[symbol] : config[string]
      end
      private_class_method :fetch
    end
  end
end
