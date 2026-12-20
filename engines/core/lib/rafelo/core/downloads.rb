# frozen_string_literal: true

module Rafelo
  module Core
    # `downloads.max_concurrent` is app-owned config/core.yml. A copy written
    # before the key existed keeps the previous default (BE-18, BE-21), and a
    # present, malformed value raises (BE-08).
    module Downloads
      DEFAULT_MAX_CONCURRENT = 2
      DEFAULT_IDLE_TIMEOUT = 30
      # The absolute cap for a stored stream is max_bytes divided by this slow
      # but acceptable rate, with two idle windows as a floor (BE-18).
      MIN_BYTES_PER_SECOND = 64 * 1024

      def self.max_concurrent(config)
        downloads = downloads_mapping(config)
        value = fetch(downloads, :max_concurrent, "max_concurrent")
        return DEFAULT_MAX_CONCURRENT if value.nil?
        return value if value.is_a?(Integer) && value.positive?

        raise ArgumentError, "config/core.yml downloads.max_concurrent must be a positive integer"
      end

      def self.idle_timeout_seconds(config)
        downloads = downloads_mapping(config)
        value = fetch(downloads, :idle_timeout_seconds, "idle_timeout_seconds")
        return DEFAULT_IDLE_TIMEOUT if value.nil?
        return value if value.is_a?(Integer) && value.positive?

        raise ArgumentError, "config/core.yml downloads.idle_timeout_seconds must be a positive integer"
      end

      def self.max_stream_seconds(max_bytes, idle_timeout_seconds)
        [ max_bytes.to_f / MIN_BYTES_PER_SECOND, idle_timeout_seconds.to_f * 2 ].max
      end

      def self.downloads_mapping(config)
        downloads = fetch(config, :downloads, "downloads")
        return {} if downloads.nil?
        unless downloads.is_a?(Hash)
          raise ArgumentError, "config/core.yml downloads must be a mapping with max_concurrent and idle_timeout_seconds"
        end

        downloads
      end
      private_class_method :downloads_mapping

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
