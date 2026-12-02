# frozen_string_literal: true

require "fileutils"
require "yaml"
require_relative "../../script/ci/payload_paths"

# The application template's name rules, payload renderer and initial commit.
# Kept in a plain object so the Rails template and its specs share one
# implementation (GEN-07).
module RafeloTemplate
  RESERVED = %w[
    Core
    DesignSystem
    Rafelo
    Engines
    App
    ExampleOrders
    ExampleCustomers
  ].freeze

  TEMPLATE_AUTHOR_NAME = "Rafelo template"
  TEMPLATE_AUTHOR_EMAIL = "template@rafelo.invalid"
  APP_VERSION = "0.1.0"

  # The flags GEN-07 requires from `rails new`. The database flag accepts
  # both the short and the long spelling.
  REQUIRED_FLAGS = %w[
    --devcontainer
    --skip-javascript
    --skip-hotwire
    --skip-jbuilder
    --skip-kamal
    --skip-solid
    --skip-test
  ].freeze

  # Directories and files that never belong to an adopted app. The predicate is
  # shared with `script/ci/kernel_update` so the copy and update walks agree.
  DEFAULT_EXCLUDES = Rafelo::PayloadPaths::DEFAULT_EXCLUDES

  module_function

  def namespace(app_name)
    app_name.to_s.split(/[_-]/).reject(&:empty?).map do |part|
      part[0].upcase + part[1..].to_s
    end.join
  end

  def reserved?(app_name, source_root: default_source_root)
    name = namespace(app_name)
    RESERVED.include?(name) || template_gem_names(source_root).include?(name) || Object.const_defined?(name)
  end

  def validate!(app_name, source_root: default_source_root)
    name = namespace(app_name)
    if RESERVED.include?(name)
      raise ArgumentError, "template: #{app_name.inspect} collides with the reserved namespace #{name}"
    end
    if template_gem_names(source_root).include?(name)
      raise ArgumentError, "template: #{app_name.inspect} collides with a template gem constant (#{name})"
    end
    if Object.const_defined?(name)
      raise ArgumentError, "template: #{app_name.inspect} is already a constant (#{name})"
    end

    name
  end

  def default_source_root
    File.expand_path("../..", __dir__)
  end

  # Every gem the template locks would be loaded before the app's code runs, so
  # an app named after one collides with its constant. Gemfile.lock lists the
  # full set; the Rails generator process has not required most of them yet.
  def template_gem_names(source_root = default_source_root)
    lock = File.join(source_root, "Gemfile.lock")
    return [] unless File.file?(lock)

    File.readlines(lock).filter_map { |line| line[/^\s{4}([A-Za-z0-9_.-]+) \(/, 1] }
      .map { |gem_name| namespace(gem_name) }.uniq
  end

  # The template asserts the `rails new` flag set and stops before writing
  # anything when a flag is missing.
  def assert_flags!(argv)
    args = Array(argv).map(&:to_s)
    missing = REQUIRED_FLAGS.reject { |flag| args.include?(flag) }
    missing << "-d postgresql (or --database=postgresql)" unless postgresql?(args)

    return true if missing.empty?

    raise ArgumentError, "template: rails new is missing #{missing.join(', ')}"
  end

  def postgresql?(args)
    args.include?("--database=postgresql") ||
      (args.include?("--database") && args[args.index("--database") + 1] == "postgresql") ||
      args.each_cons(2).any? { |flag, value| flag == "-d" && value == "postgresql" }
  end

  # Copies every payload entry, renders the app namespace, and returns the
  # written paths. The payload source is `template/payload.yml`; the template
  # repository's own `.github/` and oss-kit callers are never listed there.
  def render!(source_root:, destination:, app_name:, version:, only: nil)
    namespace = validate!(app_name, source_root: source_root)
    destination = File.expand_path(destination)
    FileUtils.mkdir_p(destination)

    written = []
    entries = payload(source_root)
    entries = entries.select { |entry| only.any? { |prefix| entry.fetch("source").start_with?(prefix) } } if only
    entries.each do |entry|
      source = File.expand_path(entry.fetch("source"), source_root)
      target_root = File.expand_path(entry.fetch("destination", entry.fetch("source")), destination)
      next if entry["optional"] && !File.exist?(source)
      raise ArgumentError, "template: source is missing: #{source}" unless File.exist?(source)

      if File.file?(source)
        write_file(source, target_root, entry.fetch("mode", "copy"), app_name, namespace)
        written << target_root.delete_prefix("#{destination}/")
      else
        payload_files(source, entry).each do |file|
          relative = file.delete_prefix("#{source}/")
          target = File.join(target_root, render_path(relative, entry.fetch("mode", "copy"), app_name, namespace))
          write_file(file, target, entry.fetch("mode", "copy"), app_name, namespace)
          written << target.delete_prefix("#{destination}/")
        end
      end
    end

    # `rails new` writes its own Dependabot config. Renovate owns dependency
    # updates (WF-06), and the payload no longer ships a replacement, so the
    # app must not keep the generated file.
    FileUtils.rm_f(File.join(destination, ".github", "dependabot.yml")) if only.nil?

    written.sort
  end

  # The template's own CI refreshes its example engines after an N-1 update
  # with this narrower pass, so the fixture proves the same namespace rendering
  # as a fresh adoption without rewriting the rest of the app.
  def render_examples!(source_root:, destination:, app_name:, version:)
    render!(
      source_root: source_root,
      destination: destination,
      app_name: app_name,
      version: version,
      only: %w[engines/example_]
    )
  end

  def write_kernel_version!(destination:, version:)
    File.write(File.join(destination, "KERNEL_VERSION"), "#{version.to_s.strip}\n")
  end

  # A fresh app starts at 0.1.0. `Rafelo::Core::Release` reads this file, and
  # the release workflow treats it like any other app version (WF-05).
  def write_app_version!(destination:, version: APP_VERSION)
    File.write(File.join(destination, "VERSION"), "#{version}\n")
  end

  # Writes an empty production credentials file encrypted with the app's own
  # `config/credentials/production.key` (BE-08, OPS-06). Rails reads that file
  # for the production environment; `config/master.key` stays for development
  # and test, and the generated production key is never committed.
  def write_production_credentials!(destination:)
    require "active_support"
    require "active_support/encrypted_configuration"
    require "securerandom"

    key_path = File.join(destination, "config", "credentials", "production.key")
    FileUtils.mkdir_p(File.dirname(key_path))
    unless File.exist?(key_path)
      File.open(key_path, File::WRONLY | File::CREAT | File::EXCL, 0o600) do |file|
        file.write(SecureRandom.hex(16))
      end
    end
    FileUtils.chmod(0o600, key_path)

    config = ActiveSupport::EncryptedConfiguration.new(
      config_path: File.join(destination, "config", "credentials", "production.yml.enc"),
      key_path: key_path,
      env_key: "RAILS_MASTER_KEY",
      raise_if_missing_key: true
    )
    config.write("--- {}\n")
  end

  # Fails on a rendered app that still carries the placeholder app name. A
  # leftover would mean a payload file missed the namespace rendering.
  def leftover_paths(destination)
    root = File.expand_path(destination)
    Dir.glob(File.join(root, "**", "*"), File::FNM_DOTMATCH).filter_map do |path|
      next unless File.file?(path)
      next if path.split(File::SEPARATOR).include?(".git")

      relative = path.delete_prefix("#{root}/")
      text = File.binread(path).dup.force_encoding(Encoding::UTF_8)
      next unless text.valid_encoding?

      relative if relative.match?(/acme/i) || text.match?(/acme/i)
    end.sort
  end

  def verify_no_placeholders!(destination, app_name:)
    # `acme` is the documented example app name; a legitimate Acme app owns
    # those occurrences.
    return if namespace(app_name) == "Acme"

    leftovers = leftover_paths(destination)
    return if leftovers.empty?

    raise ArgumentError, "template: the rendered app still contains 'acme' in #{leftovers.join(', ')}"
  end

  def commit!(destination:, message: "Initial commit from the Rafelo template")
    Dir.chdir(File.expand_path(destination)) do
      system("git", "init", "-q") unless Dir.exist?(".git")
      system("git", "symbolic-ref", "HEAD", "refs/heads/main")
      system("git", "add", "-A", exception: true)
      system(
        "git",
        "-c", "user.name=#{TEMPLATE_AUTHOR_NAME}",
        "-c", "user.email=#{TEMPLATE_AUTHOR_EMAIL}",
        "-c", "commit.gpgsign=false",
        "commit", "-q", "-m", message,
        exception: true
      )
    end

    clean_tree = Dir.chdir(File.expand_path(destination)) { `git status --porcelain --untracked-files=all` }
    raise ArgumentError, "template: the initial commit left a dirty tree" unless clean_tree.strip.empty?

    true
  end

  def payload(source_root)
    path = File.join(source_root, "template", "payload.yml")
    raise ArgumentError, "template: payload manifest is missing: #{path}" unless File.file?(path)

    manifest = YAML.safe_load_file(path, aliases: false)
    entries = Array(manifest["paths"])
    raise ArgumentError, "template: payload manifest has no paths" if entries.empty?

    entries
  end

  def payload_files(source, entry)
    return [ source ] if File.file?(source)

    excludes = Array(entry["exclude"]).map(&:to_s)
    Dir.glob(File.join(source, "**", "*"), File::FNM_DOTMATCH).select do |file|
      next false unless File.file?(file)

      relative = file.delete_prefix("#{source}/")
      next false if excluded?(relative, excludes)

      true
    end.sort
  end

  def excluded?(relative, excludes)
    Rafelo::PayloadPaths.excluded?(relative, excludes)
  end

  def write_file(source, target, mode, app_name, namespace)
    content = File.binread(source)
    text = content.dup.force_encoding(Encoding::UTF_8)
    output = if text.valid_encoding?
      render_text(text, mode.to_s, app_name, namespace)
    else
      content
    end
    output = normalize_lockfile(output) if File.basename(target) == "Gemfile.lock"

    FileUtils.mkdir_p(File.dirname(target))
    File.binwrite(target, output)
    FileUtils.chmod(File.stat(source).mode, target)
  end

  # An app-mode path carries the same app-owned Ruby names as its content, so
  # a rendered example engine lands at lib/<app>/example_orders rather than
  # the template's own lib/rafelo/example_orders.
  def render_path(path, mode, app_name, namespace)
    mode.to_s == "app" ? replace_app_paths(path, app_name) : path
  end

  def render_text(text, mode, app_name, namespace)
    case mode
    when "app"
      replace_placeholders(text, app_name, namespace)
        .gsub(/\bRafelo\b(?!::(?:Core|DesignSystem|Generators))/, namespace)
        .yield_self { |rendered| replace_app_paths(rendered, app_name) }
    when "docs"
      restore_kernel_names(text).then { |rendered| replace_placeholders(rendered, app_name, namespace) }
    when "placeholder", "github"
      replace_placeholders(text, app_name, namespace)
    else
      text
    end
  end

  # The specification copies use `Acme` as the example app. The kernel names
  # in those examples stay `Rafelo` in every adopter (GEN-07); the example
  # engines are app-owned and follow the app namespace instead.
  def restore_kernel_names(text)
    text
      .gsub("Acme::Core", "Rafelo::Core")
      .gsub("Acme::DesignSystem", "Rafelo::DesignSystem")
      .gsub("acme/core", "rafelo/core")
      .gsub("acme/design_system", "rafelo/design_system")
  end

  def replace_app_paths(text, app_name)
    slug = app_name.to_s.tr("-", "_")
    text
      .gsub(%r{(app/(?:controllers|policies|props|forms|gateways|models|jobs|public)/)rafelo/(?!core/|design_system/)}, "\\1#{slug}/")
      .gsub(%r{\blib/rafelo/(?!(?:core|design_system|page|module|domain|base|move_page|rename_module)/)}, "lib/#{slug}/")
      .gsub(%r{(engines/[a-z0-9_]+/)rafelo_([a-z0-9_]+)}, "\\1#{slug}_\\2")
      .gsub(%r{\blib/rafelo_([a-z0-9_]+)\.rb}, "lib/#{slug}_\\1.rb")
      .gsub(%r{\brafelo/(?=example_)}, "#{slug}/")
      .gsub(/\brafelo_(?=example_)/, "#{slug}_")
  end

  def replace_placeholders(text, app_name, namespace)
    slug = app_name.to_s.tr("-", "_")
    text.gsub("Acme", namespace)
      .gsub("ACME", slug.upcase)
      .gsub("acme", slug)
  end

  # Renaming a path gem changes its place in Bundler's two sorted lists. Sort
  # them back so the rendered lockfile is already what `bundle install` writes;
  # otherwise the adopted app starts with a dirty tree (GEN-04, GEN-07).
  def normalize_lockfile(text)
    lines = text.lines
    sort_lock_section!(lines, "DEPENDENCIES")
    sort_lock_section!(lines, "CHECKSUMS")
    sort_gem_specs!(lines)
    lines.join
  end

  def sort_lock_section!(lines, heading)
    start = lines.index("#{heading}\n")
    return unless start

    finish = ((start + 1)...lines.length).find { |index| lines[index].strip.empty? } || lines.length
    entries = lines[(start + 1)...finish]
    lines[(start + 1)...finish] = entries.sort_by(&:strip)
  end

  def sort_gem_specs!(lines)
    gem = lines.index("GEM\n")
    return unless gem

    specs = ((gem + 1)...lines.length).find { |index| lines[index] == "  specs:\n" }
    return unless specs

    finish = ((specs + 1)...lines.length).find { |index| lines[index].strip.empty? } || lines.length
    groups = []
    lines[(specs + 1)...finish].each do |line|
      if line.start_with?("    ") && !line.start_with?("      ")
        groups << [ line ]
      elsif groups.any?
        groups.last << line
      end
    end
    groups.each do |group|
      head, *dependencies = group
      group.replace([ head, *dependencies.sort_by(&:strip) ])
    end
    groups.sort_by! { |group| group.first.strip }
    lines[(specs + 1)...finish] = groups.flatten
  end
end
