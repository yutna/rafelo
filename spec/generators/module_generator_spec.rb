require "rails_helper"
require "fileutils"
require "json"
require "tmpdir"
require Rails.root.join("engines/core/lib/generators/rafelo/module_generator")

RSpec.describe Rafelo::Generators::ModuleGenerator do
  it "writes a wired module without editing routes or the Gemfile" do
    Dir.mktmpdir do |dir|
      Rails::Generators.invoke("rafelo:module", [ "billing_probe", "--icon", "receipt", "--skip-post-write" ], destination_root: dir)

      root = Pathname(dir)
      gemspec = root.join("engines/billing_probe/rafelo_billing_probe.gemspec")
      expect(gemspec).to exist
      expect(gemspec.read).to include('spec.authors = [ "Rafelo" ]')
      expect(gemspec.read).to include('spec.summary = "The billing_probe product module of Rafelo"')
      expect(gemspec.read).not_to include("Yutthana")
      expect(gemspec.read).not_to include("spec.license")
      expect(root.join("engines/billing_probe/config/module.rb").read).to include("Rafelo::Core::Modules.register")
      en_locale = YAML.safe_load_file(root.join("engines/billing_probe/config/locales/en.yml"))
      th_locale = YAML.safe_load_file(root.join("engines/billing_probe/config/locales/th.yml"))
      expect(en_locale.dig("en", "billing_probe", "nav", "title")).to eq("Billing probe")
      expect(th_locale.dig("th", "billing_probe", "nav", "title")).to eq("[th] Billing probe")
      engine_source = File.read(root.join("engines/billing_probe/lib/rafelo/billing_probe/engine.rb"))
      blank_before_end = engine_source.lines.each_cons(2).any? { |line, next_line| line.strip.empty? && next_line.strip == "end" }
      expect(blank_before_end).to be(false)
      expect(YAML.safe_load_file(root.join("engines/billing_probe/config/ratchets.yml"))).to eq(
        "eslint_disable" => 0,
        "rubocop_disable" => 0,
        "use_no_memo" => 0,
        "skipped_tests" => 0,
        "page_budget_overrides" => 0,
        "legacy_table_prefixes" => 0,
        "legacy_constants" => 0
      )
      expect(root.join("engines/billing_probe/app/frontend/domain/skeleton.test.ts")).to exist
      expect(File.read(root.join("engines/billing_probe/vitest.config.mts"))).to include(
        'root: fileURLToPath(new URL(".", import.meta.url))'
      )
      expect(File.read(root.join("engines/billing_probe/spec/rails_helper.rb"))).to eq("require_relative \"../../../spec/rails_helper\"\n")
      expect(YAML.safe_load_file(root.join("engines/billing_probe/config/permissions.yml"))).to eq(
        "billing_probe" => {}
      )
      expect(File.read(Rails.root.join("config/routes.rb"))).not_to include("billing_probe")
      expect(File.read(Rails.root.join("Gemfile"))).not_to include("billing_probe")
    end
  end

  # FE-17/#2255: the generated map is the one source; an unrelated object key
  # in the component is not an icon, and a name the map carries is accepted.
  it "validates --icon against the generated map" do
    Dir.mktmpdir do |dir|
      map = JSON.parse(Rails.root.join("engines/design_system/config/icon_names.json").read).fetch("names")
      invalid = "rafelo_probe_icon"
      invalid = "#{invalid}_x" while map.include?(invalid)
      generator = described_class.new(
        [ "billing_probe" ],
        { icon: invalid },
        destination_root: dir
      )

      expect { generator.create_module }.to raise_error(Thor::Error, /icon must be one of/)
      expect(Pathname(dir).join("engines/billing_probe")).not_to exist
    end
  end

  it "reads the icon names from the generated map, not the component" do
    Dir.mktmpdir do |dir|
      generator = described_class.new([ "billing_probe" ], {}, destination_root: dir)
      map = JSON.parse(Rails.root.join("engines/design_system/config/icon_names.json").read).fetch("names")

      expect(generator.send(:icon_names)).to eq(map)
      expect(map).to include("folder", "receipt")
    end
  end

  it "writes the next free navigation order as a literal computed at generation time" do
    existing = [
      Rafelo::Core::Modules::Entry.new(key: :alpha, engine: Object, path: "/alpha", permission_prefixes: [ "alpha" ], legacy_paths: {}, nav: { order: 10 }, flag: nil),
      # A module without navigation must not reset the counter.
      Rafelo::Core::Modules::Entry.new(key: :beta, engine: Object, path: "/beta", permission_prefixes: [ "beta" ], legacy_paths: {}, nav: {}, flag: nil),
      Rafelo::Core::Modules::Entry.new(key: :gamma, engine: Object, path: "/gamma", permission_prefixes: [ "gamma" ], legacy_paths: {}, nav: { order: 40 }, flag: nil)
    ]
    allow(Rafelo::Core::Modules).to receive(:all).and_return(existing)

    Dir.mktmpdir do |dir|
      Rails::Generators.invoke("rafelo:module", [ "billing_probe", "--skip-post-write" ], destination_root: dir)

      config = File.read(File.join(dir, "engines/billing_probe/config/module.rb"))
      expect(config).to match(/nav: \{ order: 50,/)
      expect(config).not_to include("Modules.all")
    end
  end

  it "restores the grant catalog when post-write fails after the sync" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      grants = root.join("config/grants.json")
      manifest = root.join("engines/existing/config/permissions.yml")
      FileUtils.mkdir_p(grants.dirname)
      FileUtils.mkdir_p(manifest.dirname)
      File.write(grants, JSON.pretty_generate("grants" => [ "core:existing:read" ]) + "\n")
      File.write(manifest, "existing:\n  widget:\n    - read\n")
      before = File.read(grants)
      synced = nil
      generator = described_class.new([ "billing_probe" ], {}, destination_root: dir)

      expect {
        generator.send(:with_rollback, root: generator.send(:root_path)) do
          FileUtils.mkdir_p(generator.send(:root_path).join("engines/billing_probe"))
          Rafelo::Generators::GrantCatalog.sync(generator.send(:root_path))
          synced = File.read(grants)
          raise "boom"
        end
      }.to raise_error(Thor::Error)

      expect(synced).not_to eq(before)
      expect(File.read(grants)).to eq(before)
      expect(root.join("engines/billing_probe")).not_to exist
    end
  end

  it "refuses a reserved name without writing files" do
    Dir.mktmpdir do |dir|
      Rails::Generators.invoke("rafelo:module", [ "core" ], destination_root: dir)
      expect(Pathname(dir).join("engines/core")).not_to exist
    end
  end

  it "refuses a name shaped like a configured locale segment" do
    allow(Rafelo::Core::Locales).to receive(:segment_pattern).and_return("[a-z]{2}_[a-z]{2}")

    Dir.mktmpdir do |dir|
      Rails::Generators.invoke("rafelo:module", [ "en_gb" ], destination_root: dir)
      expect(Pathname(dir).join("engines/en_gb")).not_to exist
    end
  end
end
