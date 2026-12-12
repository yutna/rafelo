# frozen_string_literal: true

require_relative "tree_snapshot"

module Rafelo
  module Generators
    # GEN-09: the one rollback every generator uses. The block runs against a
    # captured tree; any error restores it and becomes the Thor error the CLI
    # has always shown.
    module Rollback
      def with_rollback(root:)
        snapshot = nil
        snapshot = TreeSnapshot.capture(root)
        yield
      rescue StandardError => error
        TreeSnapshot.new(root).restore(snapshot) if snapshot
        raise Thor::Error, "generator rolled back after: #{error.message}"
      end
    end
  end
end
