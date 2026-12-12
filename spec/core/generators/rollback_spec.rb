require "rails_helper"
require "fileutils"
require "json"
require "open3"
require "tmpdir"
require Rails.root.join("engines/core/lib/generators/rafelo/base/post_write")
require Rails.root.join("engines/core/lib/generators/rafelo/module_generator")
require Rails.root.join("engines/core/lib/generators/rafelo/domain_generator")
require Rails.root.join("engines/core/lib/generators/rafelo/page_generator")
require Rails.root.join("engines/core/lib/generators/rafelo/rename_module_generator")
require Rails.root.join("engines/core/lib/generators/rafelo/move_page_generator")

FORMATTER = "npx prettier --write"

RSpec.describe "GEN-09 generator post-write order and rollback" do
  def init_repository(root)
    system("git init -q", chdir: root.to_s, exception: true)
    system("git config user.email generator@example.test", chdir: root.to_s, exception: true)
    system("git config user.name Generator", chdir: root.to_s, exception: true)
    system("git add -A", chdir: root.to_s, exception: true)
    system("git commit -qm fixture", chdir: root.to_s, exception: true)
    # A long-lived checkout packs its refs; the rollback must not touch .git.
    system("git pack-refs --all", chdir: root.to_s, exception: true)
  end

  def git_status(root)
    output, error, status = Open3.capture3("git", "status", "--porcelain", "--untracked-files=all", chdir: root.to_s)
    raise "git status failed: #{error}" unless status.success?

    output
  end

  def git_repository?(root)
    _output, _error, status = Open3.capture3("git", "rev-parse", "--git-dir", chdir: root.to_s)
    status.success?
  end

  def write_grants(root)
    FileUtils.mkdir_p(root.join("config"))
    File.write(root.join("config/grants.json"), JSON.pretty_generate("grants" => [ "existing:widgets:read" ]) + "\n")
    FileUtils.mkdir_p(root.join("engines/existing/config"))
    File.write(root.join("engines/existing/config/permissions.yml"), "existing:\n  widgets:\n    - read\n")
    File.write(root.join("engines/existing/package.yml"), YAML.dump("enforce_dependencies" => "strict", "dependencies" => []))
  end

  def run_until_failure(generator_class, arguments, root, failed_step, real_steps: [], on_failure: nil)
    commands = []
    failing = Class.new(generator_class) do
      define_method(:run_post_write_step) do |command|
        commands << command
        if real_steps.include?(command)
          system(Rails.root.join("script/ci/engine_graph").to_s, chdir: Dir.pwd, exception: true)
          true
        else
          failed = failed_step.start_with?(FORMATTER) ? command.start_with?(FORMATTER) : command == failed_step
          on_failure&.call if failed
          !failed
        end
      end
    end
    action = {
      Rafelo::Generators::ModuleGenerator => :create_module,
      Rafelo::Generators::DomainGenerator => :create_domain,
      Rafelo::Generators::PageGenerator => :create_page,
      Rafelo::Generators::RenameModuleGenerator => :rename,
      Rafelo::Generators::MovePageGenerator => :move
    }.fetch(generator_class)

    error = nil
    begin
      failing.new(arguments, {}, destination_root: root.to_s).public_send(action)
    rescue SystemExit, Thor::Error => e
      error = e
    end
    [ commands, error ]
  end

  def expect_rollback(generator_class, arguments, fixture, failed_step, real_steps: [], removed_engine: nil, after: nil)
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      fixture.call(root)
      init_repository(root)
      expect(git_status(root)).to be_empty

      commands, error = run_until_failure(generator_class, arguments, root, failed_step, real_steps: real_steps)

      expect(error).to be_present, "expected the generator to fail at #{failed_step}"
      expect(error.message).to include(failed_step)
      step_index = failed_step == FORMATTER ? Rafelo::Generators::PostWrite::STEPS.length : Rafelo::Generators::PostWrite::STEPS.index(failed_step)
      expect(step_index).not_to be_nil
      expected = Rafelo::Generators::PostWrite::STEPS.take(step_index)
      expect(commands.take(step_index)).to eq(expected)
      expect(commands.length).to eq(step_index + 1)
      expect(git_repository?(root)).to be(true), "the rollback left no git repository"
      expect(git_status(root)).to be_empty, "tree dirty after #{failed_step}:\n#{git_status(root)}"
      expect(root.join("engines", removed_engine)).not_to exist if removed_engine
      after&.call(root)
    end
  end

  def page_fixture(root)
    write_grants(root)
    FileUtils.mkdir_p(root.join("engines/billing/config/locales"))
    FileUtils.mkdir_p(root.join("engines/billing/config/contracts"))
    File.write(root.join("engines/billing/config/routes.rb"), "Rafelo::Billing::Engine.routes.draw do\nend\n")
    File.write(root.join("engines/billing/config/permissions.yml"), "--- {}\n")
    %w[en th].each do |locale|
      File.write(root.join("engines/billing/config/locales/#{locale}.yml"), "#{locale}:\n  billing: {}\n")
    end
  end

  def rename_fixture(root)
    write_grants(root)
    engine = root.join("engines/billing")
    FileUtils.mkdir_p(engine.join("config/initializers"))
    FileUtils.mkdir_p(engine.join("lib/rafelo/billing"))
    File.write(engine.join("package.yml"), YAML.dump("enforce_dependencies" => "strict", "dependencies" => []))
    File.write(engine.join("config/ratchets.yml"), YAML.dump("eslint_disable" => 0))
    File.write(engine.join("config/module.rb"), <<~RUBY)
      Rafelo::Core::Modules.register(
        key: :billing,
        engine: Object,
        path: "/billing",
        permission_prefixes: ["billing"],
        nav: { order: 10, label_key: "billing.nav.title", icon: "folder" }
      )
    RUBY
    File.write(engine.join("config/permissions.yml"), YAML.dump("billing" => { "widgets" => [ "read" ] }))
    File.write(engine.join("lib/rafelo/billing/engine.rb"), "module Rafelo::Billing; class Engine < Rails::Engine; end; end\n")
    # A long-lived checkout has run bin/check, which leaves an ignored Vite
    # cache in the engine. A failed rename must still move it back.
    FileUtils.mkdir_p(engine.join("node_modules/.vite"))
    File.write(engine.join("node_modules/.vite/deps.json"), "vite-cache\n")
    # A nested log/ or tmp/ is source, not build output, and must be restored.
    FileUtils.mkdir_p(engine.join("app/frontend/components/log"))
    File.write(engine.join("app/frontend/components/log/entry_row.tsx"), "Rafelo::Billing::LogRow\n")
    FileUtils.mkdir_p(engine.join("app/frontend/tmp"))
    File.write(engine.join("app/frontend/tmp/notes.tsx"), "Rafelo::Billing::Notes\n")
    File.write(root.join(".gitignore"), "/engines/*/node_modules/\n")
  end

  def expect_rename_restored(root)
    expect(File.read(root.join("engines/billing/node_modules/.vite/deps.json"))).to eq("vite-cache\n")
    expect(File.read(root.join("engines/billing/app/frontend/components/log/entry_row.tsx"))).to eq("Rafelo::Billing::LogRow\n")
    expect(File.read(root.join("engines/billing/app/frontend/tmp/notes.tsx"))).to eq("Rafelo::Billing::Notes\n")
  end

  def move_fixture(root)
    write_grants(root)
    source = root.join("engines/billing")
    target = root.join("engines/payments")
    [ source, target ].each { |engine| FileUtils.mkdir_p(engine.join("config")) }
    File.write(source.join("config/routes.rb"), "Rafelo::Billing::Engine.routes.draw do\n  resources :widgets\nend\n")
    File.write(source.join("config/permissions.yml"), YAML.dump("billing" => { "widgets" => [ "read" ] }))
    File.write(source.join("config/module.rb"), <<~RUBY)
      Rafelo::Core::Modules.register(
        key: :billing,
        engine: Object,
        path: "/billing",
        permission_prefixes: ["billing"],
        nav: { order: 10 }
      )
    RUBY
    File.write(target.join("config/routes.rb"), "Rafelo::Payments::Engine.routes.draw do\nend\n")
    File.write(target.join("config/permissions.yml"), YAML.dump("payments" => {}))
    File.write(target.join("config/module.rb"), <<~RUBY)
      Rafelo::Core::Modules.register(
        key: :payments,
        engine: Object,
        path: "/payments",
        permission_prefixes: ["payments"],
        nav: { order: 20 }
      )
    RUBY
    page = source.join("app/frontend/pages/widgets")
    FileUtils.mkdir_p(page)
    File.write(page.join("index.tsx"), 'export default "billing/widgets";')
  end

  it "runs the GEN-09 steps in order and finishes with the formatter" do
    expect(Rafelo::Generators::PostWrite::STEPS).to eq(
      [
        "bundle install",
        "script/ci/engine_graph",
        "npm run aliases:generate",
        "npm run permissions:generate",
        "npm run errors:generate",
        "npm run i18n:generate",
        "npm run contracts:generate"
      ]
    )
  end

  [ Rafelo::Generators::PostWrite::STEPS, FORMATTER ].flatten.each do |step|
    it "rolls the module generator back when #{step} fails" do
      expect_rollback(
        Rafelo::Generators::ModuleGenerator, [ "rollback_probe" ], method(:write_grants), step,
        removed_engine: "rollback_probe"
      )
    end

    it "rolls the domain generator back when #{step} fails" do
      expect_rollback(
        Rafelo::Generators::DomainGenerator, [ "rollback_domain" ], method(:write_grants), step,
        removed_engine: "rollback_domain"
      )
    end

    it "rolls the page generator back when #{step} fails" do
      expect_rollback(Rafelo::Generators::PageGenerator, [ "billing", "widgets" ], method(:page_fixture), step)
    end

    it "rolls the rename generator back when #{step} fails" do
      expect_rollback(
        Rafelo::Generators::RenameModuleGenerator, [ "billing", "invoicing" ], method(:rename_fixture), step,
        removed_engine: "invoicing", after: method(:expect_rename_restored)
      )
    end

    it "rolls the move generator back when #{step} fails" do
      expect_rollback(Rafelo::Generators::MovePageGenerator, [ "billing", "payments", "widgets" ], method(:move_fixture), step)
    end
  end

  {
    "module" => [ Rafelo::Generators::ModuleGenerator, [ "rollback_probe" ], :write_grants ],
    "domain" => [ Rafelo::Generators::DomainGenerator, [ "rollback_domain" ], :write_grants ],
    "page" => [ Rafelo::Generators::PageGenerator, [ "billing", "widgets" ], :page_fixture ],
    "rename" => [ Rafelo::Generators::RenameModuleGenerator, [ "billing", "invoicing" ], :rename_fixture ],
    "move" => [ Rafelo::Generators::MovePageGenerator, [ "billing", "payments", "widgets" ], :move_fixture ]
  }.each do |label, (generator_class, arguments, fixture_method)|
    it "rolls the #{label} generator back after the real engine_graph writes its root dotfile" do
      expect_rollback(
        generator_class, arguments, method(fixture_method), "npm run aliases:generate",
        real_steps: [ "script/ci/engine_graph" ]
      )
    end
  end

  {
    "module" => [ Rafelo::Generators::ModuleGenerator, "rollback_probe" ],
    "domain" => [ Rafelo::Generators::DomainGenerator, "rollback_domain" ]
  }.each do |label, (generator_class, engine)|
    it "removes the #{label} generator's ignored trees under the new engine on a rollback" do
      Dir.mktmpdir do |dir|
        root = Pathname(dir)
        write_grants(root)
        File.write(root.join(".gitignore"), "/engines/*/node_modules/\n")
        init_repository(root)
        on_failure = lambda do
          FileUtils.mkdir_p(root.join("engines", engine, "node_modules/.vite"))
          File.write(root.join("engines", engine, "node_modules/.vite/cache"), "cache\n")
          File.write(root.join("engines", engine, "tmp/notes.md"), "scratch\n")
        end

        _commands, error = run_until_failure(
          generator_class, [ engine ], root, "npm run contracts:generate", on_failure: on_failure
        )

        expect(error).to be_present
        expect(root.join("engines", engine)).not_to exist
        expect(git_status(root)).to be_empty
      end
    end
  end
end
