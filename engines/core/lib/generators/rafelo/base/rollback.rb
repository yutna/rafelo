# frozen_string_literal: true

require "fileutils"
require_relative "tree_snapshot"

module Rafelo
  module Generators
    # GEN-09: the one rollback every generator uses. The block runs against a
    # captured tree; any error restores it and becomes the Thor error the CLI
    # has always shown.
    module Rollback
      def with_rollback(root:, remove_on_rollback: [])
        moves = []
        @rollback_moves = moves
        snapshot = TreeSnapshot.capture(root)
        yield
      rescue StandardError => error
        undo_moves(moves)
        remove_on_rollback.each { |path| FileUtils.rm_rf(File.expand_path(path.to_s, root.to_s)) }
        TreeSnapshot.new(root).restore(snapshot) if snapshot
        raise Thor::Error, "generator rolled back after: #{error.message}"
      ensure
        @rollback_moves = nil
      end

      # A move of a tree the snapshot excludes, such as an engine's
      # node_modules on a rename, is undone by moving it back before the
      # snapshot is restored.
      def move_path(from, to)
        FileUtils.mv(from, to)
        @rollback_moves << [ from, to ] if @rollback_moves
        to
      end

      private

      def undo_moves(moves)
        moves.reverse_each do |from, to|
          next unless File.exist?(to) || File.symlink?(to)

          if File.exist?(from) || File.symlink?(from)
            merge_move(from, to)
          else
            FileUtils.mkdir_p(File.dirname(from))
            FileUtils.mv(to, from)
          end
        end
      end

      def merge_move(from, to)
        return unless File.directory?(from) && !File.symlink?(from)
        return unless File.directory?(to) && !File.symlink?(to)

        Dir.children(to).each do |child|
          destination = File.join(from, child)
          next if File.exist?(destination) || File.symlink?(destination)

          FileUtils.mv(File.join(to, child), destination)
        end
        Dir.rmdir(to) if (Dir.entries(to) - %w[. ..]).empty?
      end
    end
  end
end
