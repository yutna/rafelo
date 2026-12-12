# frozen_string_literal: true

require "fileutils"

module Rafelo
  module Generators
    # GEN-09: one rollback implementation for every generator. A snapshot holds
    # every file and directory under the root, dotfiles included, except the
    # build and VCS trees that no post-write step owns. Restoring it removes
    # the files and directories the run added and restores the ones it changed
    # or deleted, without touching anything that existed before the run.
    class TreeSnapshot
      # `.git` and `node_modules` hold no source at any depth. `tmp` and `log`
      # are build output only at the repository root: a nested `log/` or `tmp/`
      # is a source directory a generator may rewrite.
      EXCLUDED_ANY_DEPTH = %w[.git node_modules].freeze
      EXCLUDED_AT_ROOT = %w[tmp log].freeze

      Entry = Struct.new(:type, :content)

      def self.capture(root)
        new(root).capture
      end

      def initialize(root)
        @root = File.expand_path(root.to_s)
      end

      def capture
        files = {}
        directories = []
        each_entry do |path, stat|
          if stat.directory?
            directories << path
          elsif stat.symlink?
            files[path] = Entry.new(:symlink, File.readlink(path))
          elsif stat.file?
            files[path] = Entry.new(:file, File.binread(path))
          end
        end
        { files: files, directories: directories }
      end

      def restore(snapshot)
        current_files, current_directories = current_state
        (current_files - snapshot[:files].keys).each { |path| FileUtils.rm_f(path) }
        snapshot[:files].each { |path, entry| restore_entry(path, entry) }
        (current_directories - snapshot[:directories]).sort_by(&:length).reverse_each do |directory|
          Dir.rmdir(directory) if (Dir.entries(directory) - %w[. ..]).empty?
        rescue StandardError
          nil
        end
      end

      private

      def restore_entry(path, entry)
        if entry.type == :symlink
          return if File.symlink?(path) && File.readlink(path) == entry.content

          FileUtils.rm_rf(path)
          FileUtils.mkdir_p(File.dirname(path))
          File.symlink(entry.content, path)
        else
          return if File.file?(path) && !File.symlink?(path) && File.binread(path) == entry.content

          FileUtils.rm_rf(path)
          FileUtils.mkdir_p(File.dirname(path))
          File.binwrite(path, entry.content)
        end
      end

      def current_state
        files = []
        directories = []
        each_entry do |path, stat|
          if stat.directory?
            directories << path
          else
            files << path
          end
        end
        [ files, directories ]
      end

      def each_entry
        queue = [ @root ]
        until queue.empty?
          directory = queue.shift
          Dir.children(directory).sort.each do |name|
            path = File.join(directory, name)
            next if excluded?(path)

            stat = File.lstat(path)
            yield path, stat
            queue << path if stat.directory?
          end
        end
      end

      def excluded?(path)
        relative = path.delete_prefix("#{@root}/")
        segments = relative.split(File::SEPARATOR)
        segments.any? { |segment| EXCLUDED_ANY_DEPTH.include?(segment) } ||
          EXCLUDED_AT_ROOT.include?(segments.first)
      end
    end
  end
end
