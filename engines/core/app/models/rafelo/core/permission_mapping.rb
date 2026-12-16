# frozen_string_literal: true

require "yaml"

module Rafelo
  module Core
    # BE-03: upstream grant names mapped to permission keys through one file,
    # config/permission_mapping.yml. Loaded and validated once at boot; an
    # absent or empty file is the identity, and a grant not listed passes
    # through unchanged so PermissionSet can drop it if it is malformed.
    class PermissionMapping
      FILE = "config/permission_mapping.yml"

      def self.load(path, display_path: FILE)
        return new({}, path: display_path) unless File.exist?(path)

        document = YAML.safe_load_file(path, aliases: false)
        new(document, path: display_path)
      rescue Psych::Exception, SystemCallError => error
        raise ArgumentError, "#{display_path}: YAML error: #{error.message}"
      end

      def self.current
        Rails.application.config.x.permission_mapping || new({})
      end

      def initialize(document, path: FILE)
        @path = path.to_s
        @mapping = validate(document).transform_values(&:freeze).freeze
      end

      # Replace a listed upstream grant with its mapped keys; pass an unlisted
      # grant through unchanged.
      def map(grants)
        Array(grants).flat_map do |grant|
          name = grant.to_s
          @mapping.key?(name) ? @mapping.fetch(name) : [ grant ]
        end
      end

      private

      def refuse!(message)
        raise ArgumentError, "#{@path}: #{message}"
      end

      def validate(document)
        return {} if document.nil?

        refuse!("top level must be a mapping") unless document.is_a?(Hash)

        document.each_with_object({}) do |(key, value), mapping|
          unless key.is_a?(String) && !key.empty?
            refuse!("key #{key.inspect} must be a non-empty string")
          end
          refuse!("value for #{key.inspect} must be a list of grants") unless value.is_a?(Array)

          value.each do |grant|
            unless grant.is_a?(String) && grant.match?(PermissionSet::GRANT)
              refuse!("grant #{grant.inspect} for #{key.inspect} must match <prefix>:<resource>:<action> or a wildcard")
            end
          end
          mapping[key] = value.dup
        end
      end
    end
  end
end
