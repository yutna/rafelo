# frozen_string_literal: true

require "json"
require "pathname"
require_relative "../../../rafelo/core/permission_manifest"

module Rafelo
  module Generators
    # Keeps the fake upstream's grant catalog in step with the module manifests
    # a generator writes (BE-03). The drift spec compares the two, so a new
    # module or page must add its keys here or the generated slice fails
    # `bin/ci` before anyone can learn from it.
    module GrantCatalog
      class Malformed < StandardError
        def initialize(file:, reason:)
          super("#{file} is malformed: #{reason}; restore the valid file or fix it and run npm run permissions:generate (BE-03)")
        end
      end

      module_function

      # Rebuilds the keys of every prefix a manifest declares, so a removed or
      # renamed permission cannot leave a stale grant. Grants under any other
      # prefix belong to the app (kernel fixtures, synthetic test keys) and are
      # kept untouched.
      def sync(root, write: true)
        root = Pathname(root)
        path = root.join("config/grants.json")
        raise_malformed("file is missing") unless path.file?

        document = read_document(path)
        grants = document.fetch("grants")
        documents = manifests(root)
        generated = documents.flat_map(&:keys).uniq.sort
        owned = (documents.flat_map(&:prefixes) + generated.map { |key| key.split(":").first }).uniq
        rebuilt = (grants.reject { |grant| owned.include?(grant.split(":").first) } + generated).uniq.sort
        return false if rebuilt == grants

        # The file is app-owned: replace only its `grants` member and keep every
        # other top-level key and the document's order (#2577).
        path.write(JSON.pretty_generate(document.merge("grants" => rebuilt)) + "\n") if write
        true
      end

      def manifests(root)
        root = Pathname(root)
        Dir[root.join("engines/*/config/permissions.yml")].sort.map do |manifest_path|
          relative = manifest_path.to_s.delete_prefix("#{root}/")
          Rafelo::Core::PermissionManifest.load_file(manifest_path.to_s, display_path: relative)
        end
      end

      def manifest_keys(root)
        manifests(root).flat_map(&:keys)
      end

      class << self
        private

        def read_document(path)
          document = JSON.parse(path.read)
          raise_malformed("expected a JSON object") unless document.is_a?(Hash)

          grants = document["grants"]
          unless grants.is_a?(Array) && grants.all? { |grant| grant.is_a?(String) }
            reason = document.key?("grants") ? '"grants" must be an array of strings' : 'missing "grants"'
            raise_malformed(reason)
          end

          document
        rescue JSON::ParserError => error
          raise_malformed("invalid JSON: #{error.message}")
        rescue SystemCallError => error
          raise_malformed("cannot read: #{error.message}")
        end

        def raise_malformed(reason)
          raise Malformed.new(file: "config/grants.json", reason: reason)
        end
      end
    end
  end
end
