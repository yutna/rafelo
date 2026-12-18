# frozen_string_literal: true

require "yaml"

module Rafelo
  module Core
    # BE-03: one reader for engines/*/config/permissions.yml. Every tool that
    # reads a manifest (the permission generator, boot validation, GrantCatalog,
    # the generators, the cop, the adoption check and kernel_update) goes
    # through this class, so a manifest is valid for all of them or for none.
    # The cases are the PM1-PM13 table in docs/architecture/02_backend.md.
    class PermissionManifest
      SEGMENT = /\A[a-z][a-z0-9_]*\z/

      class Invalid < StandardError
        attr_reader :file, :yaml_path, :row

        def initialize(file:, row:, message:, yaml_path: nil)
          @file = file.to_s
          @yaml_path = yaml_path
          @row = row
          location = @yaml_path ? "#{@file} at #{@yaml_path}" : @file
          super("#{location} is malformed [#{row}]: #{message}")
        end
      end

      Entry = Data.define(:prefix, :resource, :action, :key, :constant)

      attr_reader :data, :entries, :prefixes

      def self.load_file(path, display_path: path)
        new(File.read(path), path: display_path)
      rescue SystemCallError => error
        raise Invalid.new(file: display_path, row: "PM11", message: "cannot read manifest: #{error.message}")
      end

      def self.parse(content, path: "permissions.yml")
        new(content, path: path)
      end

      def initialize(content, path:)
        @path = path.to_s
        @entries = []
        @prefixes = []
        @seen_constants = {}

        stream = parse_yaml(content)
        documents = stream.children || []
        raise invalid!("PM11", "expected one YAML document") if documents.length > 1

        root = documents.first&.root
        if root.nil? || empty_document?(root)
          @data = {}
          return
        end
        raise invalid!("PM11", "top level must be a mapping") unless root.is_a?(Psych::Nodes::Mapping)

        check_duplicate_keys(root, nil)
        raw = load_yaml(content)
        raise invalid!("PM11", "top level must be a mapping") unless raw.is_a?(Hash)

        build(raw)
        @data = raw
      end

      def keys
        @entries.map(&:key)
      end

      private

      def invalid!(row, message, yaml_path: nil)
        Invalid.new(file: @path, row: row, message: message, yaml_path: yaml_path)
      end

      def parse_yaml(content)
        Psych.parse_stream(content)
      rescue Psych::Exception, ArgumentError, TypeError => error
        raise invalid!("PM11", "YAML error: #{error.message}")
      end

      def empty_document?(root)
        root.is_a?(Psych::Nodes::Scalar) &&
          root.value.empty? &&
          root.style == Psych::Nodes::Scalar::PLAIN
      end

      def load_yaml(content)
        YAML.safe_load(content, aliases: false)
      rescue Psych::Exception, ArgumentError, TypeError => error
        raise invalid!("PM11", "YAML error: #{error.message}")
      end

      def check_duplicate_keys(mapping, yaml_path)
        seen = {}
        mapping.children.each_slice(2) do |key_node, value_node|
          next unless key_node.is_a?(Psych::Nodes::Scalar)

          key = key_node.value
          line = key_node.start_line + 1
          if seen.key?(key)
            path = yaml_path ? "#{yaml_path}.#{key}" : key.to_s
            raise invalid!("PM9", "duplicate key #{key.inspect} at lines #{seen[key]} and #{line}", yaml_path: path)
          end
          seen[key] = line
          next unless value_node.is_a?(Psych::Nodes::Mapping)

          child_path = yaml_path ? "#{yaml_path}.#{key}" : key.to_s
          check_duplicate_keys(value_node, child_path)
        end
      end

      def build(raw)
        raw.each do |prefix, resources|
          unless prefix.is_a?(String) && prefix.match?(SEGMENT)
            raise invalid!("PM7", "prefix #{prefix.inspect} must match [a-z][a-z0-9_]*")
          end

          @prefixes << prefix
          next if resources.nil?
          raise invalid!("PM11", "prefix #{prefix.inspect} must map resources", yaml_path: prefix) unless resources.is_a?(Hash)

          resources.each do |resource, actions|
            path = "#{prefix}.#{resource}"
            unless resource.is_a?(String) && resource.match?(SEGMENT)
              raise invalid!("PM7", "resource #{resource.inspect} must match [a-z][a-z0-9_]*", yaml_path: path)
            end

            if actions.nil?
              raise invalid!("PM4", "resource #{resource.inspect} must list its actions", yaml_path: path)
            end
            unless actions.is_a?(Array)
              if actions.is_a?(String)
                raise invalid!("PM3", "actions for #{resource.inspect} must be a list of strings; write #{resource}: [#{actions}]", yaml_path: path)
              else
                raise invalid!("PM5", "resource #{resource.inspect} must have a list of action strings", yaml_path: path)
              end
            end

            seen_actions = {}
            actions.each do |action|
              unless action.is_a?(String)
                raise invalid!("PM6", "action #{action.inspect} must be a string; quote it (for example \"on\")", yaml_path: path)
              end
              unless action.match?(SEGMENT)
                raise invalid!("PM7", "action #{action.inspect} must match [a-z][a-z0-9_]*", yaml_path: path)
              end
              if seen_actions.key?(action)
                raise invalid!("PM8", "action #{action.inspect} is listed twice", yaml_path: path)
              end

              seen_actions[action] = true
              key = "#{prefix}:#{resource}:#{action}"
              constant = "#{resource}_#{action}".upcase
              if (other = @seen_constants[constant])
                raise invalid!("PM10", "keys #{other} and #{key} both give constant #{constant}", yaml_path: path)
              end

              @seen_constants[constant] = key
              @entries << Entry.new(prefix: prefix, resource: resource, action: action, key: key, constant: constant)
            end
          end
        end
      end
    end
  end
end
