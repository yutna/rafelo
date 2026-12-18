# frozen_string_literal: true

require "yaml"

module Rafelo
  module Core
    # BE-03: upstream grant names mapped to permission keys through one file,
    # config/permission_mapping.yml. Loaded and validated once at boot; an
    # absent or comment-only file is the identity (an explicit empty `---`
    # document is refused), and a grant not listed passes through unchanged so
    # PermissionSet can drop it if it is malformed.
    class PermissionMapping
      FILE = "config/permission_mapping.yml"

      def self.load(path, display_path: FILE)
        return new({}, path: display_path) unless File.exist?(path)

        content = File.read(path)
        new(parse_document(content, display_path), path: display_path)
      rescue Psych::Exception, SystemCallError => error
        raise ArgumentError, "#{display_path}: YAML error: #{error.message}"
      end

      def self.parse_document(content, display_path)
        documents = Psych.parse_stream(content).children || []
        return {} if documents.empty?
        raise ArgumentError, "#{display_path}: must contain one YAML document" unless documents.length == 1

        root = documents.first.root
        raise ArgumentError, "#{display_path}: top level must be a mapping" unless root.is_a?(Psych::Nodes::Mapping)

        check_duplicate_keys(root, nil, display_path)
        YAML.safe_load(content, aliases: false)
      end

      def self.check_duplicate_keys(mapping, path, display_path)
        seen = {}
        Array(mapping.children).each_slice(2) do |key_node, value_node|
          next unless key_node.is_a?(Psych::Nodes::Scalar)

          key = key_node.value
          line = key_node.start_line + 1
          if seen.key?(key)
            where = path ? "#{path}.#{key}" : key
            raise ArgumentError, "#{display_path}: duplicate key #{where.inspect} at lines #{seen[key]} and #{line}"
          end
          seen[key] = line
          next unless value_node.is_a?(Psych::Nodes::Mapping)

          nested = path ? "#{path}.#{key}" : key
          check_duplicate_keys(value_node, nested, display_path)
        end
      end
      private_class_method :parse_document, :check_duplicate_keys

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
