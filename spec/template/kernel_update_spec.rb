# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "stringio"
require "tmpdir"
require "yaml"
require "rails_helper"
require_relative "../../template/lib/rafelo_template"
load Rails.root.join("script/ci/kernel_update").to_s

RSpec.describe "bin/kernel_update" do
  it "carries the kernel test helpers and the lint tooling" do
    expect(KernelUpdate::DEFAULT_PATHS).to include(
      "spec/rails_helper.rb", "spec/spec_helper.rb", "eslint.config.mjs",
      ".prettierignore", ".prettierrc.json", "config/ratchets.yml", "docs/contracts.md",
      "script/contracts", "script/docs", "playwright.config.ts", "spec/core", "spec/upstream",
      "app/controllers/core", ".kamal/secrets.example", "docs/deployment.md",
      "docs/operations/audit.md", "docs/operations/backup-restore.md", "docs/operations/database-roles.md",
      "docs/operations/monitoring.md", "vitest.setup.ts", "config/ci_time.yml", "config/check_cache.yml"
    )
    # #1592: the app's own aliases and graph generators write the tsconfigs
    # from the app's engine set, so the release copies are never merged.
    expect(KernelUpdate::DEFAULT_PATHS).not_to include("tsconfig.base.json", "tsconfig.tooling.json")
  end

  # #1357: a shipped kernel spec reads these fixtures, so the default update
  # must carry them. spec/fixtures/formats is the app's own release history
  # and is never merged.
  it "ships every kernel-owned spec fixture with the default update" do
    fixtures = Dir[Rails.root.join("spec/fixtures/*")].select { |path| File.directory?(path) }
      .map { |path| path.delete_prefix("#{Rails.root}/") } - [ "spec/fixtures/formats" ]

    expect(fixtures).to include("spec/fixtures/budgets", "spec/fixtures/migrations")
    expect(KernelUpdate::DEFAULT_PATHS).to include(*fixtures)
  end

  # #1357: `#` inside a %w[] literal is a word, not a comment. The comment
  # words became path entries (one of them a bare `spec`), which hid the
  # missing fixture from the N-1 proof.
  it "keeps comments and non-path words out of the app-owned path literal" do
    literal = File.read(script)[/APP_OWNED_PATHS = %w\[(.*?)\]/m, 1]

    expect(literal).not_to be_nil
    expect(literal).not_to include("#")
    expect(literal.split).to all(match(%r{\A[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)*\z}))
  end

  # GEN-07: a config a shipped guard entry point names must reach an adopter's
  # app through the default update, or be app-owned on purpose. #972 and #975
  # added config/ci_time.yml and config/check_cache.yml: the workflow and the
  # scripts that read them ship, but the update left the files behind, so every
  # job aborted on the missing file.
  it "ships every config file a shipped CI entry point names" do
    sources = [ "config/ci.rb", ".github/workflows/ci.yml", *Dir["script/ci/*"].select { |path| File.file?(path) } ]
    named = sources.flat_map { |path| File.read(path).scan(%r{\bconfig/[\w./-]+\.yml\b}) }
      .uniq.select { |path| File.file?(path) }

    expect(named).not_to be_empty
    covered = KernelUpdate::DEFAULT_PATHS + KernelUpdate::APP_OWNED_PATHS
    uncovered = named.reject do |path|
      covered.any? { |entry| path == entry || path.start_with?("#{entry}/") }
    end
    expect(uncovered).to be_empty
  end

  # WF-03: the payload's CODEOWNERS is the guard list an adopter's
  # guard_approval reads. It must name the same guard paths as this
  # repository's, or a guard change merges there without an owner.
  it "lists the same guard paths in the payload CODEOWNERS" do
    guard_paths = lambda do |path|
      File.readlines(path).filter_map { |line| line[/\A\/(\S+)/, 1] }
    end
    expect(guard_paths.call("template/.github/CODEOWNERS")).to match_array(
      guard_paths.call(".github/CODEOWNERS") - root_only_paths
    )
  end

  # WF-03/SEC-16: a root-only entry is a guard path this repository owns and an
  # adopted app does not have. If a shared guard path is listed here, the
  # template never guards it in an adopter, and a normal change to it merges
  # there without an owner. root_only_paths are repository paths and
  # adopter_paths are rendered adopter destinations; this check does not map a
  # template source path to its rendered destination (for example
  # template/.github/workflows/ci.yml -> .github/workflows/ci.yml), so a
  # root-only source entry that renders elsewhere is not detected here. The
  # CODEOWNERS parity spec above guards the list (WF-03, #1983).
  describe "root-only guard paths" do
    it "lists only paths an adopted app does not have" do
      shipped = root_only_paths.select { |path| shipped_to_adopters?(path, adopter_paths) }
      expect(shipped).to be_empty, "root-only paths shipped to adopters: #{shipped.join(", ")}"
    end

    it "rejects a shared path reclassified as root-only" do
      shared = "app/frontend/entrypoints/application.tsx"
      expect(adopter_paths).to include(shared)
      reclassified = root_only_paths + [ shared ]

      expect(reclassified.select { |path| shipped_to_adopters?(path, adopter_paths) }).to eq([ shared ])
    end

    it "rejects a shared directory reclassified as root-only, with or without a trailing slash" do
      expect(adopter_paths).to include("app/frontend/entrypoints/application.tsx")

      [ "app/frontend/", "app/frontend" ].each do |directory|
        reclassified = root_only_paths + [ directory ]

        expect(reclassified.select { |path| shipped_to_adopters?(path, adopter_paths) }).to eq([ directory ])
      end
    end
  end

  def root_only_paths
    %w[
      template/.github/CODEOWNERS
      template/adopter/spec/fixtures/formats/
      spec/ci/approvals_spec.rb
      spec/template/kernel_update_spec.rb
    ]
  end

  def shipped_to_adopters?(path, adopter_paths)
    prefix = path.delete_suffix("/")
    adopter_paths.any? { |file| file == prefix || file.start_with?("#{prefix}/") }
  end

  def adopter_paths
    source_root = File.expand_path("../..", __dir__)
    RafeloTemplate.payload(source_root).flat_map do |entry|
      source = File.expand_path(entry.fetch("source"), source_root)
      target = entry.fetch("destination", entry.fetch("source"))
      if File.file?(source)
        [ target ]
      else
        RafeloTemplate.payload_files(source, entry).map do |file|
          relative = file.delete_prefix("#{source}/")
          File.join(
            target,
            RafeloTemplate.render_path(
              relative, entry.fetch("mode", "copy"), "smoke_shop", "SmokeShop"
            )
          )
        end
      end
    end
  end

  # GEN-07: the updater reads the same payload as the template renderer. A
  # local --source tree carries generated and ignored paths the template never
  # copies; they must not count as shipped kernel files.
  it "does not treat ignored build paths as shipped" do
    Dir.mktmpdir("rafelo-kernel-") do |root|
      write_release(root, version: "0.2.0", files: {
        "engines/core/app/models/real.rb" => "real\n",
        "engines/core/tmp/scratch.rb" => "scratch\n",
        "engines/core/node_modules/pkg/index.js" => "ignored\n",
        "engines/core/public/vite/app.js" => "built\n",
        "engines/core/log/development.log" => "log\n",
        "engines/core/.DS_Store" => "junk\n",
        "engines/core/app/.idea/workspace.xml" => "junk\n",
        "engines/core/app/models/._real.rb" => "junk\n",
        "engines/core/.rspec_status" => "junk\n"
      })

      release = KernelUpdate::Release.new(version: "0.2.0", source: root, workspace: root)

      expect(release.shipped?("engines/core/app/models/real.rb")).to be(true)
      expect(release.shipped?("engines/core/tmp/scratch.rb")).to be(false)
      expect(release.shipped?("engines/core/node_modules/pkg/index.js")).to be(false)
      expect(release.shipped?("engines/core/public/vite/app.js")).to be(false)
      expect(release.shipped?("engines/core/log/development.log")).to be(false)
      expect(release.shipped?("engines/core/.DS_Store")).to be(false)
      expect(release.shipped?("engines/core/app/.idea/workspace.xml")).to be(false)
      expect(release.shipped?("engines/core/app/models/._real.rb")).to be(false)
      expect(release.shipped?("engines/core/.rspec_status")).to be(false)
    end
  end

  # #1059: a payload folder ships the dotfiles inside it. The pins canary's
  # peer-set fixture needs its .ruby-version and .npmrc, and the scheduled
  # N-1 update failed without them.
  it "carries the dotfiles a payload folder ships" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          base = {
            "spec/enforcement/fixtures/pins/full_legal/Gemfile" => "source \"https://rubygems.org\"\n",
            "spec/enforcement/fixtures/pins/peer_set_bad/.npmrc" => "save-exact=false\n"
          }
          target = base.merge(
            "spec/enforcement/fixtures/pins/peer_set_bad/.npmrc" => "save-exact=true\n",
            "spec/enforcement/fixtures/pins/peer_set_bad/.ruby-version" => "ruby-4.0.9\n",
            "spec/enforcement/fixtures/pins/peer_set_bad/renovate.json" => "{}\n"
          )
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(app_root, version: "0.1.0", files: base)

          _out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "spec/enforcement/fixtures/pins/peer_set_bad/.ruby-version")))
            .to eq("ruby-4.0.9\n")
          expect(File.read(File.join(app_root, "spec/enforcement/fixtures/pins/peer_set_bad/.npmrc")))
            .to eq("save-exact=true\n")
        end
      end
    end
  end

  # #1592: tsconfig.base.json and tsconfig.tooling.json are generated from
  # the app's engine set by the app's own aliases/graph scripts. An app with
  # an engine added or the examples deleted must not conflict on a file
  # nobody hand-edited, so the update regenerates both instead of merging the
  # release copies.
  it "regenerates the generated tsconfigs from the app instead of merging them" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: {
            "tsconfig.base.json" => "{\"release\":\"base\"}\n",
            "tsconfig.tooling.json" => "{\"release\":\"base\"}\n"
          })
          write_release(target_root, version: "0.2.0", files: {
            "tsconfig.base.json" => "{\"release\":\"target\"}\n",
            "tsconfig.tooling.json" => "{\"release\":\"target\"}\n"
          })
          write_app(app_root, version: "0.1.0", files: {
            "mise.toml" => File.read(Rails.root.join("mise.toml")),
            "tsconfig.base.json" => "{\"app\":\"customized\"}\n",
            "tsconfig.tooling.json" => "{\"app\":\"customized\"}\n",
            "package.json" => JSON.generate("scripts" => {
              "aliases:generate" => "node script/generate.js base",
              "graph:generate" => "node script/generate.js tooling"
            }),
            "script/generate.js" => <<~JS
              const fs = require("node:fs");
              const name = process.argv[2] === "base" ? "tsconfig.base.json" : "tsconfig.tooling.json";
              fs.writeFileSync(name, JSON.stringify({ generated: process.argv[2] }) + "\\n");
            JS
          })

          out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root
          )

          expect(status).to be_success, err
          expect(out).to include("regenerated the frontend aliases", "regenerated the engine tsconfigs")
          expect(File.read(File.join(app_root, "tsconfig.base.json"))).to eq("{\"generated\":\"base\"}\n")
          expect(File.read(File.join(app_root, "tsconfig.tooling.json"))).to eq("{\"generated\":\"tooling\"}\n")
        end
      end
    end
  end

  # #2249: a kernel-carried spec reads the generated icon map, so a pass that
  # leaves it missing or stale is not complete.
  it "regenerates the design-system API after a clean update" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "engines/core/app/models/core_file.rb" => "base\n" })
          write_release(target_root, version: "0.2.0", files: { "engines/core/app/models/core_file.rb" => "target\n" })
          files = api_generator_files("node script/contracts/api.js")
            .merge("engines/core/app/models/core_file.rb" => "base\n")
          write_app(app_root, version: "0.1.0", files: files)

          out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

          expect(status).to be_success, err
          expect(out).to include("regenerated the design-system API")
          expect(File.read(File.join(app_root, "engines/design_system/config/icon_names.json")))
            .to eq("{\"names\":[\"alert\"]}\n")
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
        end
      end
    end
  end

  it "leaves the pass for --continue when the design-system API generator fails" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "engines/core/app/models/core_file.rb" => "base\n" })
          write_release(target_root, version: "0.2.0", files: { "engines/core/app/models/core_file.rb" => "target\n" })
          files = api_generator_files("node script/contracts/fail.js")
            .merge("script/contracts/fail.js" => "process.exit(1)\n", "engines/core/app/models/core_file.rb" => "base\n")
          write_app(app_root, version: "0.1.0", files: files)

          _out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

          expect(status.exitstatus).to eq(2)
          expect(err).to include("api:generate failed", "--continue")
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.1.0\n")

          File.write(File.join(app_root, "package.json"), JSON.generate("scripts" => { "api:generate" => "node script/contracts/api.js" }))
          out, err, status = run_update("0.2.0", "--root", app_root, "--continue")

          expect(status).to be_success, err
          expect(out).to include("regenerated the design-system API", "finished the update to 0.2.0")
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
          expect(File.exist?(File.join(app_root, "tmp/kernel_update.json"))).to be(false)
        end
      end
    end
  end

  def docs_generator_files(script)
    {
      "mise.toml" => File.read(Rails.root.join("mise.toml")),
      "package.json" => JSON.generate("scripts" => { "docs:generate" => script }),
      "script/docs/generate.js" => <<~JS
        const fs = require("node:fs");
        fs.mkdirSync("docs/architecture", { recursive: true });
        fs.writeFileSync("docs/architecture/00_README.md", "generated\\n");
      JS
    }
  end

  def api_generator_files(script)
    {
      "mise.toml" => File.read(Rails.root.join("mise.toml")),
      "package.json" => JSON.generate("scripts" => { "api:generate" => script }),
      "script/contracts/api.js" => <<~JS
        const fs = require("node:fs");
        fs.mkdirSync("engines/design_system/config", { recursive: true });
        fs.writeFileSync("engines/design_system/config/icon_names.json", "{\\"names\\":[\\"alert\\"]}\\n");
      JS
    }
  end

  # #1060: the generated docs are app-owned, so the update runs the app's own
  # generator; otherwise the updated copy fails docs:check.
  it "regenerates the app-owned generated docs after a clean update" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "engines/core/app/models/core_file.rb" => "base\n" })
          write_release(target_root, version: "0.2.0", files: { "engines/core/app/models/core_file.rb" => "target\n" })
          write_app(app_root, version: "0.1.0", files: docs_generator_files("node script/docs/generate.js")
            .merge("engines/core/app/models/core_file.rb" => "base\n"))

          out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

          expect(status).to be_success, err
          expect(out).to include("regenerated the app-owned generated docs")
          expect(File.read(File.join(app_root, "docs/architecture/00_README.md"))).to eq("generated\n")
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
        end
      end
    end
  end

  it "refuses to finish an update when the docs generator fails" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "engines/core/app/models/core_file.rb" => "base\n" })
          write_release(target_root, version: "0.2.0", files: { "engines/core/app/models/core_file.rb" => "target\n" })
          files = docs_generator_files("node script/docs/fail.js")
            .merge("script/docs/fail.js" => "process.exit(1)\n", "engines/core/app/models/core_file.rb" => "base\n")
          write_app(app_root, version: "0.1.0", files: files)

          _out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

          expect(status.exitstatus).to eq(2)
          expect(err).to include("docs:generate failed")
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.1.0\n")
        end
      end
    end
  end

  # #1585: a package.json that parses but is not an object has no scripts; the
  # updater names it instead of raising NoMethodError/TypeError from a non-Hash.
  it "names a package.json that is not a JSON object" do
    [ "not json\n", "[]\n", "null\n" ].each do |body|
      Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
        write_app(app_root, version: "0.2.0", files: { "package.json" => body })

        _out, err, status = run_update("0.2.0", "--root", app_root)

        expect(status.exitstatus).to eq(2), body.inspect
        expect(err).to include("cannot read package.json", "--continue")
      end
    end
  end

  # #1585: the app's generator is a local npm script with no deadline of its
  # own; a hung one would block the update forever. The updater gives it a
  # ceiling and stops the whole process group.
  it "stops a generator that does not finish" do
    Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
      write_app(app_root, version: "0.2.0", files: {
        "mise.toml" => File.read(Rails.root.join("mise.toml")),
        "package.json" => JSON.generate(
          "scripts" => { "docs:generate" => "node -e 'setTimeout(() => {}, 60000)'" }
        )
      })
      stub_const("KernelUpdate::GENERATOR_TIMEOUT_SECONDS", 0.5)
      stub_const("KernelUpdate::GENERATOR_KILL_GRACE_SECONDS", 2)

      expect do
        KernelUpdate::CLI.new([ "0.2.0", "--root", app_root ]).run
      end.to raise_error(KernelUpdate::Error, /docs:generate failed; it did not finish within 0\.5 seconds/)
    end
  end

  # #1068: the update must say why it skipped the generated docs, or a later
  # docs:check failure has no traceable cause.
  it "names a missing docs:generate script when it skips the generated docs" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "engines/core/app/models/core_file.rb" => "base\n" })
          write_release(target_root, version: "0.2.0", files: { "engines/core/app/models/core_file.rb" => "target\n" })
          write_app(app_root, version: "0.1.0", files: {
            "engines/core/app/models/core_file.rb" => "base\n",
            "package.json" => JSON.generate("scripts" => { "lint" => "eslint ." })
          })

          out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

          expect(status).to be_success, err
          expect(out).to include("skipped the app-owned generated docs: package.json has no docs:generate script")
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
        end
      end
    end
  end

  it "names a missing package.json when it skips the generated docs" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "engines/core/app/models/core_file.rb" => "base\n" })
          write_release(target_root, version: "0.2.0", files: { "engines/core/app/models/core_file.rb" => "target\n" })
          write_app(app_root, version: "0.1.0", files: { "engines/core/app/models/core_file.rb" => "base\n" })

          out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

          expect(status).to be_success, err
          expect(out).to include("skipped the app-owned generated docs: package.json is missing")
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
        end
      end
    end
  end

  it "regenerates the app-owned generated docs after --continue" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "config/errors.yml" => "one: 1\n" })
          write_release(target_root, version: "0.2.0", files: { "config/errors.yml" => "one: 2\n" })
          files = { "config/errors.yml" => "one: 3\n" }.merge(docs_generator_files("node script/docs/generate.js"))
          write_app(app_root, version: "0.1.0", files: files)

          _out, _err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)
          expect(status.exitstatus).to eq(1)

          File.write(File.join(app_root, "config/errors.yml"), "one: 3\n")
          out, err, status = run_update("0.2.0", "--root", app_root, "--continue")

          expect(status).to be_success, err
          expect(out).to include("regenerated the app-owned generated docs")
          expect(File.read(File.join(app_root, "docs/architecture/00_README.md"))).to eq("generated\n")
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
        end
      end
    end
  end

  # #1067: an older updater can finish a merge without the tables, leaving
  # KERNEL_VERSION at the target. The installed updater's version-equal run is
  # the recovery path; the regeneration is idempotent.
  # #1583: the version-equal examples pass explicit sources, so a regression
  # that removes the fast path falls into the merge path with the fixtures
  # instead of downloading the release; the output assertions still fail.
  # #1612: the sources are not used on this path, and the run says so.
  it "regenerates the generated docs on a version-equal run" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "config/errors.yml" => "one: 1\n" })
          write_release(target_root, version: "0.2.0", files: { "config/errors.yml" => "one: 2\n" })
          write_app(app_root, version: "0.2.0", files: docs_generator_files("node script/docs/generate.js"))

          out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root
          )

          expect(status).to be_success, err
          expect(out).to include("regenerated the app-owned generated docs", "KERNEL_VERSION is already 0.2.0")
          expect(err).to include("not used on a version-equal run")
          expect(File.read(File.join(app_root, "docs/architecture/00_README.md"))).to eq("generated\n")
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
        end
      end
    end
  end

  it "regenerates the generated docs on a version-equal --continue" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "config/errors.yml" => "one: 1\n" })
          write_release(target_root, version: "0.2.0", files: { "config/errors.yml" => "one: 2\n" })
          write_app(app_root, version: "0.2.0", files: docs_generator_files("node script/docs/generate.js"))

          out, err, status = run_update(
            "0.2.0", "--root", app_root, "--continue",
            "--base-source", base_root, "--source", target_root
          )

          expect(status).to be_success, err
          expect(out).to include("regenerated the app-owned generated docs", "KERNEL_VERSION is already 0.2.0")
          expect(err).to include("not used on a version-equal run")
          expect(File.read(File.join(app_root, "docs/architecture/00_README.md"))).to eq("generated\n")
        end
      end
    end
  end

  # #1578/#1606: every merge flag needs the base, not only --app-owned.
  it "refuses each merge flag on a version-equal run without --base-version" do
    cases = [
      [ "--app-owned" ],
      [ "--migrate-generated" ],
      [ "--include", "design_system/app/frontend" ]
    ]

    cases.each do |flags|
      Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
        write_app(app_root, version: "0.2.0", files: {})

        _out, err, status = run_update("0.2.0", "--root", app_root, *flags)

        expect(status.exitstatus).to eq(2), flags.inspect
        expect(err).to include("--base-version")
        expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
      end
    end
  end

  # #1596: a tree at the target with markers must not report "already".
  it "refuses conflict markers on a version-equal run" do
    Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
      write_app(app_root, version: "0.2.0", files: {
        "config/errors.yml" => "<<<<<<< HEAD\none: 1\n=======\none: 2\n>>>>>>> branch\n"
      })

      out, err, status = run_update("0.2.0", "--root", app_root)

      expect(status.exitstatus).to eq(2)
      expect(err).to include("resolve them before refreshing")
      expect(out).not_to include("KERNEL_VERSION is already 0.2.0")
      expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
    end
  end

  # #1582: a version-equal refresh installs nothing; the merge pass with
  # --base-version carries a new updater file onto a tree already at the
  # target.
  it "installs a new updater file on a version-equal tree with --base-version" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "script/docs/tool.js" => "old\n" })
          write_release(target_root, version: "0.2.0", files: {
            "script/docs/tool.js" => "new\n",
            "script/docs/new-file.js" => "new tool\n"
          })
          write_app(app_root, version: "0.2.0", files: { "script/docs/tool.js" => "old\n" })

          expect(File.exist?(File.join(app_root, "script/docs/new-file.js"))).to be(false)

          _out, err, status = run_update("0.2.0", "--root", app_root)

          expect(status).to be_success, err
          expect(File.exist?(File.join(app_root, "script/docs/new-file.js"))).to be(false)
          expect(File.read(File.join(app_root, "script/docs/tool.js"))).to eq("old\n")

          _out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-version", "0.1.0",
            "--base-source", base_root, "--source", target_root
          )

          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "script/docs/tool.js"))).to eq("new\n")
          expect(File.read(File.join(app_root, "script/docs/new-file.js"))).to eq("new tool\n")
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
        end
      end
    end
  end

  it "refuses merge flags on --continue" do
    Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
      write_app(app_root, version: "0.2.0", files: {})

      _out, err, status = run_update("0.2.0", "--root", app_root, "--continue", "--app-owned")

      expect(status).not_to be_success
      expect(err).to include("--base-version")
      expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
    end
  end

  # #1624: every refused flag is covered, not only --app-owned.
  it "refuses each merge flag on --continue and names it in the hint" do
    cases = [
      [ [ "--app-owned" ], "--app-owned" ],
      [ [ "--migrate-generated" ], "--migrate-generated" ],
      [ [ "--include", "design_system/app/frontend" ], "--include design_system/app/frontend" ]
    ]

    cases.each do |flags, named|
      Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
        write_app(app_root, version: "0.2.0", files: {})

        _out, err, status = run_update("0.2.0", "--root", app_root, "--continue", *flags)

        expect(status.exitstatus).to eq(2), flags.inspect
        expect(err).to include(named, "--base-version")
        expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
      end
    end
  end

  # #1623: copying the hint must not leave an engine one release behind.
  it "carries every requested --include folder into the --continue hint" do
    Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
      write_app(app_root, version: "0.2.0", files: {})

      _out, err, status = run_update(
        "0.2.0", "--root", app_root, "--continue",
        "--app-owned", "--migrate-generated",
        "--include", "design_system/app/frontend", "--include", "design_system/config/locales"
      )

      expect(status.exitstatus).to eq(2)
      expect(err).to include(
        "--app-owned", "--migrate-generated",
        "--include design_system/app/frontend", "--include design_system/config/locales",
        "--base-version"
      )
    end
  end

  # #1581: a --continue with no record cannot prove a merge ran. The old
  # updater wrote the target version here and left every file at the base.
  it "refuses --continue when no update record proves a merge ran" do
    Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
      write_app(app_root, version: "0.1.0", files: { "engines/core/app/models/core_file.rb" => "base\n" })

      out, err, status = run_update("0.2.0", "--root", app_root, "--continue")

      expect(status.exitstatus).to eq(2)
      expect(err).to include("no update in progress", "--base-version")
      expect(out).not_to include("KERNEL_VERSION is already 0.2.0")
      expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.1.0\n")
      expect(File.read(File.join(app_root, "engines/core/app/models/core_file.rb"))).to eq("base\n")
    end
  end

  # #1581: an update interrupted before its merge finished keeps a `merging`
  # record; --continue must not complete it.
  it "refuses --continue after an update stopped before its merge finished" do
    Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
      write_app(app_root, version: "0.1.0", files: {})
      write_update_record(app_root, version: "0.2.0", base: "0.1.0", phase: "merging")

      _out, err, status = run_update("0.2.0", "--root", app_root, "--continue")

      expect(status.exitstatus).to eq(2)
      expect(err).to include("stopped before its merge finished", "--base-version 0.1.0")
      expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.1.0\n")
    end
  end

  # #2254: an interrupted pass recorded the flags it used; the recovery
  # command must carry every one of them, and the printed command must work.
  it "recovers an interrupted pass with the flags it recorded" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: {
            "engines/core/app/models/core_file.rb" => "base\n",
            "config/core.yml" => "base\n",
            "engines/design_system/app/frontend/button.tsx" => "base button\n"
          })
          write_release(target_root, version: "0.2.0", files: {
            "engines/core/app/models/core_file.rb" => "target\n",
            "config/core.yml" => "target\n",
            "engines/design_system/app/frontend/button.tsx" => "target button\n"
          })
          write_app(app_root, version: "0.1.0", files: {
            "engines/core/app/models/core_file.rb" => "base\n",
            "config/core.yml" => "base\n",
            "engines/design_system/app/frontend/button.tsx" => "base button\n"
          })
          write_update_record(app_root, version: "0.2.0", base: "0.1.0", phase: "merging",
            includes: [ "design_system/app/frontend" ], app_owned: true,
            source: target_root, base_source: base_root)
          write_kernel_update_wrapper(app_root)

          _out, err, status = run_update("0.2.0", "--root", app_root)

          expect(status.exitstatus).to eq(2)
          expect(err).to include(
            "--root #{app_root}", "--app-owned", "--include design_system/app/frontend",
            "--base-version 0.1.0", "--source #{target_root}", "--base-source #{base_root}",
            "stash or commit"
          )

          command = err[/then run (bin\/kernel_update .+)$/, 1]
          expect(command).not_to be_nil
          FileUtils.rm_f(File.join(app_root, "tmp", "kernel_update.json"))
          out, err, status = run_printed_command(command, app_root)

          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "config/core.yml"))).to eq("target\n")
          expect(File.read(File.join(app_root, "engines/design_system/app/frontend/button.tsx")))
            .to eq("target button\n")
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
        end
      end
    end
  end

  # #2254: --continue cannot add a refresh to a merge that already ran; the
  # hint names the finish step first, then a command that works.
  it "finishes the recorded pass before the requested refresh" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "config/core.yml" => "base\n" })
          write_release(target_root, version: "0.2.0", files: { "config/core.yml" => "target\n" })
          write_app(app_root, version: "0.2.0", files: { "config/core.yml" => "base\n" })
          write_update_record(app_root, version: "0.2.0", base: "0.1.0", phase: "merged",
            source: target_root, base_source: base_root)
          write_kernel_update_wrapper(app_root)

          _out, err, status = run_update(
            "0.2.0", "--root", app_root, "--continue", "--app-owned"
          )

          expect(status.exitstatus).to eq(2)
          expect(err).to include("bin/kernel_update 0.2.0 --continue")
          command = err[/then (bin\/kernel_update .+) for the requested refresh/, 1]
          expect(command).to include("--root #{app_root}", "--base-version 0.1.0", "--app-owned",
            "--base-source #{base_root}", "--source #{target_root}")

          out, err, status = run_update("0.2.0", "--root", app_root, "--continue")
          expect(status).to be_success, err
          expect(out).to include("finished the update to 0.2.0")
          expect(File.read(File.join(app_root, "config/core.yml"))).to eq("base\n")

          out, err, status = run_printed_command(command, app_root)
          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "config/core.yml"))).to eq("target\n")
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
        end
      end
    end
  end

  # #2277: the record owns the conflicts the hint must name.
  it "names the recorded conflicts in the --continue flags hint" do
    Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
      write_app(app_root, version: "0.2.0", files: {})
      write_update_record(app_root, version: "0.2.0", base: "0.1.0", phase: "conflicted",
        conflicts: [ "config/errors.yml" ])

      _out, err, status = run_update("0.2.0", "--root", app_root, "--continue", "--app-owned")

      expect(status.exitstatus).to eq(2)
      expect(err).to include("resolving config/errors.yml", "bin/kernel_update 0.2.0 --continue")
    end
  end

  # #2277: a stale CLI target must not replace the recorded one.
  it "names the record target version in the --continue flags hint" do
    Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
      write_app(app_root, version: "0.2.0", files: {})
      write_update_record(app_root, version: "0.2.0", base: "0.1.0", phase: "merged")

      _out, err, status = run_update("0.3.0", "--root", app_root, "--continue", "--app-owned")

      expect(status.exitstatus).to eq(2)
      expect(err).to include("bin/kernel_update 0.2.0 --continue", "--base-version 0.1.0")
    end
  end

  # #2254/F5: a record whose phase this updater does not know proves nothing.
  it "refuses an update record with an unknown phase" do
    Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
      write_app(app_root, version: "0.2.0", files: {})
      write_update_record(app_root, version: "0.2.0", base: "0.1.0", phase: "bogus")

      _out, err, status = run_update("0.2.0", "--root", app_root, "--continue")

      expect(status.exitstatus).to eq(2)
      expect(err).to include("unknown phase", "\"bogus\"")
      expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")

      _out, err, status = run_update("0.2.0", "--root", app_root)
      expect(status.exitstatus).to eq(2)
      expect(err).to include("unknown phase")
    end
  end

  # #1615: the message names what happened, including the conflict count.
  it "finishes a merge whose generated docs failed and names the recorded pass" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "engines/core/app/models/core_file.rb" => "base\n" })
          write_release(target_root, version: "0.2.0", files: { "engines/core/app/models/core_file.rb" => "target\n" })
          files = docs_generator_files("node script/docs/fail.js")
            .merge("script/docs/fail.js" => "process.exit(1)\n", "engines/core/app/models/core_file.rb" => "base\n")
          write_app(app_root, version: "0.1.0", files: files)

          _out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

          expect(status.exitstatus).to eq(2)
          expect(err).to include("--continue")
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.1.0\n")
          expect(File.read(File.join(app_root, "engines/core/app/models/core_file.rb"))).to eq("target\n")

          File.write(File.join(app_root, "package.json"), JSON.generate("scripts" => { "docs:generate" => "node script/docs/generate.js" }))
          out, err, status = run_update("0.2.0", "--root", app_root, "--continue")

          expect(status).to be_success, err
          expect(out).to include("regenerated the app-owned generated docs", "finished the update to 0.2.0")
          expect(out).not_to include("resolved conflicts")
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
          expect(File.exist?(File.join(app_root, "tmp/kernel_update.json"))).to be(false)
        end
      end
    end
  end

  it "records and removes the pass around a clean update" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "engines/core/app/models/core_file.rb" => "base\n" })
          write_release(target_root, version: "0.2.0", files: { "engines/core/app/models/core_file.rb" => "target\n" })
          write_app(app_root, version: "0.1.0", files: { "engines/core/app/models/core_file.rb" => "base\n" })

          _out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

          expect(status).to be_success, err
          expect(File.exist?(File.join(app_root, "tmp/kernel_update.json"))).to be(false)
        end
      end
    end
  end

  it "refuses a new pass while a recorded update is unfinished" do
    Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
      write_app(app_root, version: "0.1.0", files: {})
      write_update_record(app_root, version: "0.2.0", base: "0.1.0", phase: "conflicted",
        conflicts: [ "config/errors.yml" ])

      _out, err, status = run_update("0.2.0", "--root", app_root)

      expect(status.exitstatus).to eq(2)
      expect(err).to include("bin/kernel_update 0.2.0 --continue")
      expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.1.0\n")
    end
  end

  # #1611: a base equal to the target compares every file with itself.
  it "refuses a --base-version equal to the target" do
    Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
      write_app(app_root, version: "0.2.0", files: {})

      _out, err, status = run_update("0.2.0", "--root", app_root, "--base-version", "0.2.0", "--app-owned")

      expect(status.exitstatus).to eq(2)
      expect(err).to include("equals the target", "the version the app came from")
      expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
    end
  end

  # #1584: the merge moves forward only. A target below KERNEL_VERSION would
  # delete files the app already has and write an older version, so the app
  # can pass CI on the older release and reintroduce a fixed issue.
  it "refuses a target older than KERNEL_VERSION" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.10.0", files: { "engines/core/app/models/core_file.rb" => "new\n" })
          write_release(target_root, version: "0.9.9", files: { "engines/core/app/models/core_file.rb" => "old\n" })
          write_app(app_root, version: "0.10.0", files: { "engines/core/app/models/core_file.rb" => "new\n" })

          _out, err, status = run_update(
            "0.9.9", "--root", app_root, "--base-source", base_root, "--source", target_root
          )

          expect(status.exitstatus).to eq(2)
          expect(err).to include("cannot downgrade", "0.9.9", "0.10.0")
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.10.0\n")
          expect(File.read(File.join(app_root, "engines/core/app/models/core_file.rb"))).to eq("new\n")
        end
      end
    end
  end

  # #1590/SEC-13: the updater writes only inside the app root. A tree it did
  # not author can point a managed file outside with a symlink; the pass must
  # refuse instead of writing the target content through it.
  it "refuses a managed file that is a symlink outside the app tree" do
    base = { "bin/check" => "#!/usr/bin/env ruby\nputs :base\n" }
    target = { "bin/check" => "#!/usr/bin/env ruby\nputs :target\n" }

    Dir.mktmpdir("rafelo-kernel-outside-") do |outside_root|
      Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
        Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
          Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
            outside = File.join(outside_root, "outside.rb")
            File.write(outside, "outside\n")
            write_release(base_root, version: "0.1.0", files: base)
            write_release(target_root, version: "0.2.0", files: target)
            write_app(app_root, version: "0.1.0", files: {})
            FileUtils.mkdir_p(File.join(app_root, "bin"))
            File.symlink(outside, File.join(app_root, "bin/check"))

            _out, err, status = run_update(
              "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root
            )

            expect(status.exitstatus).to eq(2)
            expect(err).to include("bin/check", "symlink")
            expect(File.read(outside)).to eq("outside\n")
            expect(File.symlink?(File.join(app_root, "bin/check"))).to be(true)
          end
        end
      end
    end
  end

  # The same class as the file symlink: an ancestor directory the updater
  # would create a managed file under can be a symlink outside the tree.
  it "refuses a managed path whose parent directory is a symlink outside the app tree" do
    base = { "script/ci/tool" => "puts :base\n" }
    target = { "script/ci/tool" => "puts :target\n" }

    Dir.mktmpdir("rafelo-kernel-outside-") do |outside_root|
      Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
        Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
          Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
            outside = File.join(outside_root, "script")
            FileUtils.mkdir_p(outside)
            write_release(base_root, version: "0.1.0", files: base)
            write_release(target_root, version: "0.2.0", files: target)
            write_app(app_root, version: "0.1.0", files: {})
            File.symlink(outside, File.join(app_root, "script"))

            _out, err, status = run_update(
              "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root
            )

            expect(status.exitstatus).to eq(2)
            expect(err).to include("script/ci/tool", "symlink")
            expect(File).not_to exist(File.join(outside, "ci/tool"))
          end
        end
      end
    end
  end

  it "names the recorded base version in the --continue hint" do
    Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
      write_app(app_root, version: "0.2.0", files: {})
      write_update_record(app_root, version: "0.2.0", base: "0.1.0", phase: "merged")

      _out, err, status = run_update("0.2.0", "--root", app_root, "--continue", "--include", "design_system/forms")

      expect(status.exitstatus).to eq(2)
      expect(err).to include("--base-version 0.1.0", "--include design_system/forms")
    end
  end

  it "refreshes an app-owned file on a version-equal run with --base-version" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "config/core.yml" => "base\n" })
          write_release(target_root, version: "0.2.0", files: { "config/core.yml" => "target\n" })
          write_app(app_root, version: "0.2.0", files: { "config/core.yml" => "base\n" })

          _out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-version", "0.1.0",
            "--base-source", base_root, "--source", target_root, "--app-owned"
          )

          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "config/core.yml"))).to eq("target\n")
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
        end
      end
    end
  end

  it "refreshes the core controllers, the deploy secrets example, and the operations docs" do
    base = {
      "app/controllers/core/metrics_controller.rb" => "module Rafelo::Core\n  class MetricsController\n  end\nend\n",
      ".kamal/secrets.example" => "RAILS_MASTER_KEY=$(cat config/master.key)\n",
      "docs/deployment.md" => "First deploy: old order\n",
      "docs/operations/audit.md" => "Old audit runbook\n",
      "docs/operations/backup-restore.md" => "Old restore runbook\n",
      "docs/operations/database-roles.md" => "Old role runbook\n"
    }
    target = {
      "app/controllers/core/metrics_controller.rb" => "module Rafelo::Core\n  class MetricsController\n    def show = head(:ok)\n  end\nend\n",
      ".kamal/secrets.example" => "RAILS_MASTER_KEY=$RAILS_MASTER_KEY\n",
      "docs/deployment.md" => "First deploy: new order\n",
      "docs/operations/audit.md" => "New audit runbook\n",
      "docs/operations/backup-restore.md" => "New restore runbook\n",
      "docs/operations/database-roles.md" => "New role runbook\n"
    }

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(app_root, version: "0.1.0", files: base)

          _out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

          expect(status).to be_success, err
          target.each do |relative, content|
            expect(File.read(File.join(app_root, relative))).to eq(content), relative
          end
        end
      end
    end
  end

  it "renders docs placeholders without touching the kernel names" do
    base = {
      "docs/operations/backup-restore.md" =>
        "# Ops\nUse Acme::Core and acme/core with ACME and acme.\nold command\n"
    }
    target = {
      "docs/operations/backup-restore.md" =>
        "# Ops\nUse Acme::Core and acme/core with ACME and acme.\nnew command\n"
    }
    local = {
      "docs/operations/backup-restore.md" =>
        "# Ops\nUse Rafelo::Core and rafelo/core with SMOKE_SHOP and smoke_shop.\nold command\n"
    }

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(app_root, version: "0.1.0", files: local)

          _out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "docs/operations/backup-restore.md"))).to eq(
            "# Ops\nUse Rafelo::Core and rafelo/core with SMOKE_SHOP and smoke_shop.\nnew command\n"
          )
        end
      end
    end
  end

  it "keeps app-owned paths behind the --app-owned option" do
    expect(KernelUpdate::APP_OWNED_PATHS).to include(
      "app/controllers/application_controller.rb", "app/controllers/sessions_controller.rb",
      "app/frontend", "app/models", "app/policies", "app/props",
      "config/contracts/pages", "config/locales", "config/monitoring", "e2e", "engines/design_system/e2e", "AGENTS.md", "config/application.rb",
      "config/database.yml", "config/storage.yml", "config/frontend_react.mts", "lib/tasks",
      "package.json", "package-lock.json", "renovate.json", ".devcontainer", "Dockerfile",
      "spec/config", "spec/requests", "spec/support", "spec/tasks",
      "docs/architecture/04_contracts.md"
    )
    expect(KernelUpdate::DEFAULT_PATHS).not_to include(*KernelUpdate::APP_OWNED_PATHS)
  end

  it "updates an unchanged app-owned locale source only with --app-owned" do
    base = { "config/locales/en.yml" => "en:\n  app:\n    title: Base\n" }
    target = { "config/locales/en.yml" => "en:\n  app:\n    title: Target\n" }

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(app_root, version: "0.1.0", files: base)

          _out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root
          )
          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "config/locales/en.yml"))).to eq(base.fetch("config/locales/en.yml"))

          _out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-version", "0.1.0",
            "--base-source", base_root, "--source", target_root, "--app-owned"
          )
          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "config/locales/en.yml"))).to eq(target.fetch("config/locales/en.yml"))
        end
      end
    end
  end

  it "renames the app-owned Renovate config on the --app-owned pass" do
    base = { "renovate.json5" => "{\"packageRules\":[]}\n" }
    target = { "renovate.json" => "{\"packageRules\":[]}\n" }

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(app_root, version: "0.1.0", files: base)

          _out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-version", "0.1.0",
            "--base-source", base_root, "--source", target_root, "--app-owned"
          )

          expect(status).to be_success, err
          expect(File).not_to exist(File.join(app_root, "renovate.json5"))
          expect(File.read(File.join(app_root, "renovate.json"))).to eq(target.fetch("renovate.json"))
        end
      end
    end
  end

  it "carries an unchanged app-owned controller and props only with --app-owned" do
    base = {
      "app/controllers/sessions_controller.rb" => "class SessionsController\n  def create = 1\nend\n",
      "app/props/sessions_new_props.rb" => "class SessionsNewProps\n  def form_href = nil\nend\n"
    }
    target = {
      "app/controllers/sessions_controller.rb" => "class SessionsController\n  def create = 2\nend\n",
      "app/props/sessions_new_props.rb" => "class SessionsNewProps\n  def form_href = \"/\"\nend\n"
    }

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(app_root, version: "0.1.0", files: base)

          _out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root
          )
          expect(status).to be_success, err
          base.each do |path, content|
            expect(File.read(File.join(app_root, path))).to eq(content)
          end

          _out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-version", "0.1.0",
            "--base-source", base_root, "--source", target_root, "--app-owned"
          )
          expect(status).to be_success, err
          target.each do |path, content|
            expect(File.read(File.join(app_root, path))).to eq(content)
          end
        end
      end
    end
  end

  # #1079: the CT-01 topic table names every shared prop key. When the kernel
  # adds one, the update must carry the table or docs:check fails.
  it "carries an unchanged CT-01 topic table only with --app-owned" do
    base = { "docs/architecture/04_contracts.md" => "| `app` | object | Shared: `name` |\n" }
    target = { "docs/architecture/04_contracts.md" => "| `app` | object | Shared: `name`, `signInHref` |\n" }

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(app_root, version: "0.1.0", files: base)

          _out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root
          )
          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "docs/architecture/04_contracts.md")))
            .to eq(base.fetch("docs/architecture/04_contracts.md"))

          _out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-version", "0.1.0",
            "--base-source", base_root, "--source", target_root, "--app-owned"
          )
          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "docs/architecture/04_contracts.md")))
            .to eq(target.fetch("docs/architecture/04_contracts.md"))
        end
      end
    end
  end

  it "leaves a customized CT-01 topic table alone even when --app-owned is given" do
    base = { "docs/architecture/04_contracts.md" => "| `app` | object | Shared: `name` |\n" }
    target = { "docs/architecture/04_contracts.md" => "| `app` | object | Shared: `name`, `signInHref` |\n" }
    local = { "docs/architecture/04_contracts.md" => "| `app` | object | Shared: `name` (our note) |\n" }

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(app_root, version: "0.1.0", files: local)

          _out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-version", "0.1.0",
            "--base-source", base_root, "--source", target_root, "--app-owned"
          )
          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "docs/architecture/04_contracts.md")))
            .to eq(local.fetch("docs/architecture/04_contracts.md"))
        end
      end
    end
  end

  it "leaves a customized app-owned file alone even when --app-owned is given" do
    base = { "config/locales/en.yml" => "en:\n  app:\n    title: Base\n    nav: Base\n" }
    target = { "config/locales/en.yml" => "en:\n  app:\n    title: Target\n    nav: Base\n" }
    local = { "config/locales/en.yml" => "en:\n  app:\n    title: Base\n    nav: Custom\n" }

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(app_root, version: "0.1.0", files: local)

          _out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-version", "0.1.0",
            "--base-source", base_root, "--source", target_root, "--app-owned"
          )

          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "config/locales/en.yml"))).to eq(local.fetch("config/locales/en.yml"))
        end
      end
    end
  end

  # #502: the kernel test helpers are kernel-owned paths; a base-to-target
  # change to spec/rails_helper.rb must reach the app through the default
  # update, not only appear in DEFAULT_PATHS.
  it "updates a kernel-owned spec change from the base release" do
    base = {
      "spec/core/audit_spec.rb" => "resource = \"rafelo/example_orders/orders\"\n",
      "spec/rails_helper.rb" => "require \"rafelo/rails_helper\"\n"
    }
    target = {
      "spec/core/audit_spec.rb" => "resource = \"admin/orders\"\n",
      "spec/rails_helper.rb" => "require \"rafelo/rails_helper\"\nrequire \"rafelo/audit_helper\"\n"
    }

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(app_root, version: "0.1.0", files: base)

          _out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root
          )

          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "spec/core/audit_spec.rb"))).to eq(target.fetch("spec/core/audit_spec.rb"))
          expect(File.read(File.join(app_root, "spec/rails_helper.rb"))).to eq(target.fetch("spec/rails_helper.rb"))
        end
      end
    end
  end

  it "migrates the kernel-owned synthetic grants and keeps the app's own grants" do
    manifest = "example_orders:\n  order: [read]\n"
    base = {
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "billing:invoice:read", "example_orders:order:read" ],
        "generated" => [ "example_orders:order:read" ]
      ),
      "engines/example_orders/config/permissions.yml" => manifest
    }
    target = {
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "drift:invoice:read", "example_orders:order:read" ]
      ),
      "engines/example_orders/config/permissions.yml" => manifest
    }
    app = local_files(base).merge(
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "billing:invoice:read", "custom:keep:read", "example_orders:order:read" ],
        "generated" => [ "example_orders:order:read" ]
      )
    )

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(app_root, version: "0.1.0", files: app)

          _out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root
          )

          expect(status).to be_success, err
          document = JSON.parse(File.read(File.join(app_root, "config/grants.json")))
          expect(document.fetch("grants")).to eq([ "custom:keep:read", "drift:invoice:read", "example_orders:order:read" ])
          expect(document.fetch("generated")).to eq([ "example_orders:order:read" ])
        end
      end
    end
  end

  it "skips a non-Hash grants document without crashing or touching it" do
    manifest = "example_orders:\n  order: [read]\n"
    base = {
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "billing:invoice:read", "example_orders:order:read" ]
      ),
      "engines/example_orders/config/permissions.yml" => manifest
    }
    target = {
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "drift:invoice:read", "example_orders:order:read" ]
      ),
      "engines/example_orders/config/permissions.yml" => manifest
    }

    [ "null\n", "\"text\"\n", "[ 1, 2 ]\n" ].each do |content|
      Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
        Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
          Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
            write_release(base_root, version: "0.1.0", files: base)
            write_release(target_root, version: "0.2.0", files: target)
            write_app(app_root, version: "0.1.0",
                      files: local_files(base).merge("config/grants.json" => content))

            out, err, status = run_update(
              "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root
            )

            expect(status).to be_success, err
            expect(out).to include(
              "skipped the synthetic grants: config/grants.json is malformed; " \
              "fix it and run bin/kernel_update 0.2.0 --root #{app_root} --base-version 0.1.0 --source #{target_root} --base-source #{base_root}"
            )
            expect(File.read(File.join(app_root, "config/grants.json"))).to eq(content)
          end
        end
      end
    end
  end

  it "names a missing app grants file when it skips the synthetic grants" do
    manifest = "example_orders:\n  order: [read]\n"
    base = {
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "billing:invoice:read", "example_orders:order:read" ]
      ),
      "engines/example_orders/config/permissions.yml" => manifest
    }
    target = {
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "drift:invoice:read", "example_orders:order:read" ]
      ),
      "engines/example_orders/config/permissions.yml" => manifest
    }

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(
            app_root, version: "0.1.0",
            files: local_files(base).reject { |path, _| path == "config/grants.json" }
          )

          out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root
          )

          expect(status).to be_success, err
          expect(out).to include(
            "skipped the synthetic grants: config/grants.json is missing; " \
            "fix it and run bin/kernel_update 0.2.0 --root #{app_root} --base-version 0.1.0 --source #{target_root} --base-source #{base_root}"
          )
          expect(File).not_to exist(File.join(app_root, "config/grants.json"))
        end
      end
    end
  end

  it "names a malformed permissions manifest when it skips the synthetic grants" do
    manifest = "example_orders:\n  order: [read]\n"
    base = {
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "billing:invoice:read", "example_orders:order:read" ]
      ),
      "engines/example_orders/config/permissions.yml" => manifest
    }
    target = {
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "drift:invoice:read", "example_orders:order:read" ]
      ),
      "engines/example_orders/config/permissions.yml" => manifest
    }
    broken = "example_orders:\n  order: [read\n"

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(
            app_root, version: "0.1.0",
            files: local_files(base).merge(
              "engines/example_orders/config/permissions.yml" => broken
            )
          )

          out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root
          )

          expect(status).to be_success, err
          expect(out).to include(
            "skipped the synthetic grants: engines/example_orders/config/permissions.yml is malformed [PM11]:",
            "fix it and run bin/kernel_update 0.2.0 --root #{app_root} --base-version 0.1.0 --source #{target_root} --base-source #{base_root}"
          )
          expect(File.read(File.join(app_root, "config/grants.json")))
            .to eq(local_files(base).fetch("config/grants.json"))
        end
      end
    end
  end

  it "names a wrong-typed permissions manifest action shape when it skips the synthetic grants" do
    manifest = "example_orders:\n  order: [read]\n"
    base = {
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "billing:invoice:read", "example_orders:order:read" ]
      ),
      "engines/example_orders/config/permissions.yml" => manifest
    }
    target = {
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "drift:invoice:read", "example_orders:order:read" ]
      ),
      "engines/example_orders/config/permissions.yml" => manifest
    }
    broken_manifests = {
      "a mapping" => "example_orders:\n  order:\n    read: true\n",
      "a number" => "example_orders:\n  order: 7\n",
      "false" => "example_orders:\n  order: false\n",
      "null" => "example_orders:\n  order: null\n",
      "a scalar action" => "example_orders:\n  order: read\n",
      "a non-string action" => "example_orders:\n  order: [read, 7]\n",
      "a duplicate action" => "example_orders:\n  order: [read, read]\n",
      "a bad segment" => "example_orders:\n  order: [Read]\n"
    }

    broken_manifests.each do |label, broken|
      Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
        Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
          Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
            write_release(base_root, version: "0.1.0", files: base)
            write_release(target_root, version: "0.2.0", files: target)
            write_app(
              app_root, version: "0.1.0",
              files: local_files(base).merge(
                "engines/example_orders/config/permissions.yml" => broken
              )
            )

            out, err, status = run_update(
              "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root
            )

            expect(status).to be_success, "#{label}: #{err}"
            expect(out).to include(
              "skipped the synthetic grants: engines/example_orders/config/permissions.yml at example_orders.order is malformed",
              "fix it and run bin/kernel_update 0.2.0 --root #{app_root} --base-version 0.1.0 --source #{target_root} --base-source #{base_root}"
            ), "expected #{label} to be refused"
            expect(File.read(File.join(app_root, "config/grants.json")))
              .to eq(local_files(base).fetch("config/grants.json"))
          end
        end
      end
    end
  end

  it "names a missing module permissions manifest when it skips the synthetic grants" do
    manifest = "example_orders:\n  order: [read]\n"
    base = {
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "billing:invoice:read", "example_orders:order:read" ]
      ),
      "engines/example_orders/config/module.rb" => "# module\n",
      "engines/example_orders/config/permissions.yml" => manifest
    }
    target = {
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "drift:invoice:read", "example_orders:order:read" ]
      ),
      "engines/example_orders/config/module.rb" => "# module\n",
      "engines/example_orders/config/permissions.yml" => manifest
    }

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(
            app_root, version: "0.1.0",
            files: local_files(base).reject do |path, _|
              path == "engines/example_orders/config/permissions.yml"
            end
          )

          out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root
          )

          expect(status).to be_success, err
          expect(out).to include(
            "skipped the synthetic grants: engines/example_orders/config/permissions.yml is missing; " \
            "fix it and run bin/kernel_update 0.2.0 --root #{app_root} --base-version 0.1.0 --source #{target_root} --base-source #{base_root}"
          )
          expect(File.read(File.join(app_root, "config/grants.json")))
            .to eq(local_files(base).fetch("config/grants.json"))
        end
      end
    end
  end

  it "names a release grants file missing when it skips the synthetic grants" do
    manifest = "example_orders:\n  order: [read]\n"
    base = {
      "engines/example_orders/config/permissions.yml" => manifest
    }
    target = {
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "drift:invoice:read", "example_orders:order:read" ]
      ),
      "engines/example_orders/config/permissions.yml" => manifest
    }
    grants = JSON.pretty_generate("grants" => [ "example_orders:order:read" ])

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(
            app_root, version: "0.1.0",
            files: local_files(base).merge("config/grants.json" => grants)
          )

          out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root
          )

          expect(status).to be_success, err
          expect(out).to include(
            "skipped the synthetic grants: config/grants.json is missing in the base release 0.1.0; " \
            "fix it and run bin/kernel_update 0.2.0 --root #{app_root} --base-version 0.1.0 --source #{target_root} --base-source #{base_root}"
          )
          expect(File.read(File.join(app_root, "config/grants.json"))).to eq(grants)
        end
      end
    end
  end

  # #2601: the printed skip remedy repeats the whole invocation so it can be
  # run verbatim from another tree; before the fix it dropped --root and both
  # local sources.
  it "prints a skip remedy that repeats --root and the local sources" do
    manifest = "example_orders:\n  order: [read]\n"
    base = {
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "billing:invoice:read", "example_orders:order:read" ]
      ),
      "engines/example_orders/config/permissions.yml" => manifest
    }
    target = {
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "drift:invoice:read", "example_orders:order:read" ]
      ),
      "engines/example_orders/config/permissions.yml" => manifest
    }

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          Dir.mktmpdir("rafelo-kernel-decoy-") do |decoy_root|
            write_release(base_root, version: "0.1.0", files: base)
            write_release(target_root, version: "0.2.0", files: target)
            write_app(app_root, version: "0.1.0",
                      files: local_files(base).merge("config/grants.json" => "null\n"))
            write_app(decoy_root, version: "0.1.0",
                      files: { "config/grants.json" => "{\"grants\": []}\n" })
            write_kernel_update_wrapper(decoy_root)

            out, err, status = run_update(
              "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root
            )
            expect(status).to be_success, err
            command = out[/fix it and run (bin\/kernel_update .+)$/, 1]
            expect(command).to include(
              "--root #{app_root}", "--base-version 0.1.0",
              "--source #{target_root}", "--base-source #{base_root}"
            )

            File.write(
              File.join(app_root, "config/grants.json"),
              JSON.pretty_generate(
                "grants" => [ "billing:invoice:read", "custom:keep:read", "example_orders:order:read" ]
              ) + "\n"
            )
            run_out, run_err, run_status = run_printed_command(command, decoy_root)

            expect(run_status).to be_success, run_err
            expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
            expect(File.read(File.join(decoy_root, "KERNEL_VERSION"))).to eq("0.1.0\n")
            expect(run_out).to include("updated KERNEL_VERSION to 0.2.0")
          end
        end
      end
    end
  end

  it "leaves a document whose grants are already current untouched" do
    manifest = "example_orders:\n  order: [read]\n"
    base = {
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "billing:invoice:read", "example_orders:order:read" ]
      ),
      "engines/example_orders/config/permissions.yml" => manifest
    }
    target = {
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "drift:invoice:read", "example_orders:order:read" ]
      ),
      "engines/example_orders/config/permissions.yml" => manifest
    }
    content = "{\n    \"generated\": [],\n    \"grants\": [\n        \"drift:invoice:read\",\n        \"example_orders:order:read\"\n    ]\n}\n"

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(app_root, version: "0.1.0",
                    files: local_files(base).merge("config/grants.json" => content))

          _out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root
          )

          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "config/grants.json"))).to eq(content)
        end
      end
    end
  end

  it "keeps a grant the app's manifest declares when the base release used the same key synthetically" do
    manifest = "billing:\n  invoice: [read, create]\n"
    base = {
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "billing:invoice:read", "example_orders:order:read" ]
      ),
      "engines/example_orders/config/permissions.yml" => "example_orders:\n  order: [read]\n"
    }
    target = {
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "drift:invoice:read", "example_orders:order:read" ]
      ),
      "engines/example_orders/config/permissions.yml" => "example_orders:\n  order: [read]\n"
    }
    app = local_files(base).merge(
      "config/grants.json" => JSON.pretty_generate(
        "grants" => [ "billing:invoice:create", "billing:invoice:read", "example_orders:order:read" ]
      ),
      "engines/billing/config/permissions.yml" => manifest
    )

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(app_root, version: "0.1.0", files: app)

          _out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root
          )

          expect(status).to be_success, err
          grants = JSON.parse(File.read(File.join(app_root, "config/grants.json"))).fetch("grants")
          expect(grants).to eq(
            [ "billing:invoice:create", "billing:invoice:read", "drift:invoice:read", "example_orders:order:read" ]
          )
        end
      end
    end
  end

  let(:script) { File.expand_path("../../script/ci/kernel_update", __dir__) }

  def write_release(root, version:, files:)
    FileUtils.mkdir_p(root)
    File.write(File.join(root, "VERSION"), "#{version}\n")
    manifest = {
      "paths" => [
        { "source" => "app", "mode" => "app" },
        { "source" => ".kamal" },
        { "source" => "docs", "mode" => "docs" },
        { "source" => "engines/core" },
        { "source" => "engines/design_system" },
        { "source" => "engines/example_orders" },
        { "source" => "script/ci" },
        { "source" => "script/contracts" },
        { "source" => "script/docs" },
        { "source" => "bin", "mode" => "app" },
        { "source" => "spec", "mode" => "app" },
        { "source" => "lib", "mode" => "app" },
        { "source" => "config", "mode" => "app" },
        { "source" => "package.json", "mode" => "app" },
        { "source" => "package-lock.json", "mode" => "app" },
        { "source" => "tsconfig.base.json" },
        { "source" => "tsconfig.tooling.json" },
        { "source" => ".devcontainer", "mode" => "app" },
        { "source" => "Dockerfile", "mode" => "app" },
        { "source" => ".opencode" },
        { "source" => "template/.github", "destination" => ".github", "mode" => "github" }
      ]
    }
    FileUtils.mkdir_p(File.join(root, "template"))
    File.write(File.join(root, "template", "payload.yml"), YAML.dump(manifest))

    files.each do |relative, content|
      path = File.join(root, relative)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, content)
      FileUtils.chmod(0o755, path) if relative.start_with?("bin/")
    end
  end

  def write_app(root, version:, files:)
    FileUtils.mkdir_p(File.join(root, "config"))
    File.write(File.join(root, "config", "application.rb"), <<~RUBY)
      # frozen_string_literal: true

      module SmokeShop
        class Application < Rails::Application
        end
      end
    RUBY
    File.write(File.join(root, "KERNEL_VERSION"), "#{version}\n")
    File.write(File.join(root, "VERSION"), "#{version}\n")

    files.each do |relative, content|
      path = File.join(root, relative)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, content)
    end
  end

  def write_update_record(root, version:, base:, phase:, conflicts: [], includes: [], app_owned: false,
    migrate_generated: false, source: nil, base_source: nil)
    path = File.join(root, "tmp", "kernel_update.json")
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, JSON.pretty_generate(
      "format" => KernelUpdate::JOURNAL_FORMAT,
      "version" => version,
      "base" => base,
      "includes" => includes,
      "app_owned" => app_owned,
      "migrate_generated" => migrate_generated,
      "source" => source,
      "base_source" => base_source,
      "phase" => phase,
      "conflicts" => conflicts
    ))
  end

  def write_kernel_update_wrapper(root)
    path = File.join(root, "bin", "kernel_update")
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, "#!/usr/bin/env ruby\nexec(#{RbConfig.ruby.inspect}, #{script.inspect}, *ARGV)\n")
    FileUtils.chmod(0o755, path)
  end

  # Runs the exact printed string from the app root, through its own
  # bin/kernel_update, so no flag is added by the test.
  def run_printed_command(command, root)
    Open3.capture3("sh", "-c", command, chdir: root)
  end

  def run_update(*arguments)
    Open3.capture3(RbConfig.ruby, script, *arguments)
  end

  let(:base_files) do
    {
      "engines/core/app/models/core_file.rb" => "base core\n",
      "spec/upstream/drift_spec.rb" => "base drift\n",
      "script/ci/tool" => "#!/usr/bin/env ruby\nputs :base\n",
      "script/contracts/permissions" => "puts :base\n",
      "bin/check" => "#!/usr/bin/env ruby\nputs :base\n",
      "bin/kernel_update" => "#!/usr/bin/env ruby\nputs :base\n",
      "spec/fixtures/hostile_urls.json" => "[]\n",
      "config/budgets.yml" => "Acme::Budget\nmax: 1\n",
      "engines/design_system/forms/button.tsx" => "forms base\n",
      "engines/design_system/tables/table.tsx" => "tables base\n",
      "engines/example_orders/lib/example_orders/engine.rb" => "example base\n",
      ".opencode/skills/oo-test/SKILL.md" => "skill base\n"
    }
  end

  let(:target_files) do
    base_files.merge(
      "engines/core/app/models/core_file.rb" => "target core\n",
      "engines/core/app/models/new_file.rb" => "new core\n",
      "spec/upstream/drift_spec.rb" => "target drift\n",
      "script/ci/tool" => "#!/usr/bin/env ruby\nputs :target\n",
      "script/contracts/permissions" => "puts :target\n",
      "bin/check" => "#!/usr/bin/env ruby\nputs :target\n",
      "bin/kernel_update" => "#!/usr/bin/env ruby\nputs :target\n",
      "spec/fixtures/hostile_urls.json" => "[\"target\"]\n",
      "config/budgets.yml" => "Acme::Budget\nmax: 2\n",
      "engines/design_system/forms/button.tsx" => "forms target\n",
      "engines/design_system/tables/table.tsx" => "tables target\n",
      "engines/example_orders/lib/example_orders/engine.rb" => "example target\n",
      ".opencode/skills/oo-test/SKILL.md" => "skill target\n"
    )
  end

  def local_files(base)
    base.transform_values { |content| content.gsub("Acme", "SmokeShop") }
  end

  it "updates the default kernel paths, renders the namespace and updates KERNEL_VERSION" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base_files)
          write_release(target_root, version: "0.2.0", files: target_files)
          write_app(app_root, version: "0.1.0", files: local_files(base_files))

          _out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "engines/core/app/models/core_file.rb"))).to eq("target core\n")
          expect(File.read(File.join(app_root, "engines/core/app/models/new_file.rb"))).to eq("new core\n")
          expect(File.read(File.join(app_root, "spec/upstream/drift_spec.rb"))).to eq("target drift\n")
          expect(File.read(File.join(app_root, "script/ci/tool"))).to include(":target")
          expect(File.read(File.join(app_root, "script/contracts/permissions"))).to include(":target")
          expect(File.read(File.join(app_root, "bin/check"))).to include(":target")
          expect(File.read(File.join(app_root, "bin/kernel_update"))).to include(":target")
          expect(File.read(File.join(app_root, "spec/fixtures/hostile_urls.json"))).to include("target")
          expect(File.read(File.join(app_root, "config/budgets.yml"))).to eq("SmokeShop::Budget\nmax: 2\n")
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")

          expect(File.read(File.join(app_root, "engines/design_system/forms/button.tsx"))).to eq("forms base\n")
          expect(File.read(File.join(app_root, "engines/example_orders/lib/example_orders/engine.rb"))).to eq("example base\n")
          expect(File.read(File.join(app_root, ".opencode/skills/oo-test/SKILL.md"))).to eq("skill base\n")
        end
      end
    end
  end

  # #1357: the default pass, without --app-owned, carries a spec fixture the
  # app does not have yet and updates the one it has. Before, only the
  # accidental `spec` comment word let the second pass ship it, so an adopter
  # running the documented default update got a kernel spec with no data.
  it "ships new and changed spec fixtures with the default update" do
    base = {
      "spec/fixtures/budgets/two_upstreams.yml" => "defaults:\n  old: true\n"
    }
    target = {
      "spec/fixtures/budgets/two_upstreams.yml" => "defaults:\n  new: true\n",
      "spec/fixtures/migrations/concurrent_index_example.rb" => "class Example\nend\n"
    }

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(app_root, version: "0.1.0", files: base)

          _out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root
          )

          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "spec/fixtures/budgets/two_upstreams.yml")))
            .to eq(target["spec/fixtures/budgets/two_upstreams.yml"])
          expect(File.read(File.join(app_root, "spec/fixtures/migrations/concurrent_index_example.rb")))
            .to eq(target["spec/fixtures/migrations/concurrent_index_example.rb"])
        end
      end
    end
  end

  it "compares non-ASCII kernel files by bytes" do
    base = { "script/ci/tool" => "#!/usr/bin/env ruby\nputs \"base — dash\"\n" }
    target = { "script/ci/tool" => "#!/usr/bin/env ruby\nputs \"target — dash\"\n" }

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(app_root, version: "0.1.0", files: target)

          _out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "script/ci/tool"))).to eq(target.fetch("script/ci/tool"))
        end
      end
    end
  end

  it "writes conflict markers for a genuinely customized non-ASCII kernel file" do
    base = { "script/ci/tool" => "#!/usr/bin/env ruby\nputs \"base — dash\"\n" }
    target = { "script/ci/tool" => "#!/usr/bin/env ruby\nputs \"target — dash\"\n" }
    local = { "script/ci/tool" => "#!/usr/bin/env ruby\nputs \"custom — dash\"\n" }

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(app_root, version: "0.1.0", files: local)

          _out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

          expect(status.exitstatus).to eq(1)
          expect(err).not_to include("Encoding::CompatibilityError")
          expect(File.read(File.join(app_root, "script/ci/tool"))).to include(
            "<<<<<<<", "custom — dash", "=======", "target — dash", ">>>>>>>"
          )
        end
      end
    end
  end

  it "updates the app-owned specs, tasks, packaging and container names that follow the app name" do
    base = {
      "config/database.yml" => "role: rafelo_runtime\n",
      "config/storage.yml" => "bucket: rafelo-production\n",
      "spec/config/database_roles_spec.rb" => "ENV[\"RAFELO_DATABASE_ROLE\"]\n",
      "spec/requests/write_flow_spec.rb" => "cookie: rafelo_session\n",
      "spec/support/authentication.rb" => "rafelo_session\n",
      "spec/tasks/restore_spec.rb" => "ENV[\"RAFELO_DATABASE_ROLE\"]\n",
      "lib/tasks/restore.rake" => "ENV[\"RAFELO_DATABASE_ROLE\"]\n",
      "package.json" => "{\"name\":\"rafelo\"}\n",
      "package-lock.json" => "{\"name\":\"rafelo\"}\n",
      ".devcontainer/compose.yaml" => "image: rafelo-devcontainer\n",
      "Dockerfile" => "ARG RAFELO_NAME\n"
    }
    target = base.transform_values do |content|
      content.gsub("RAFELO", "ACME").gsub("rafelo", "acme")
    end

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(app_root, version: "0.1.0", files: base)

          _out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "config/database.yml"))).to eq("role: rafelo_runtime\n")
          expect(File.read(File.join(app_root, "spec/config/database_roles_spec.rb"))).to eq("ENV[\"RAFELO_DATABASE_ROLE\"]\n")
          expect(File.read(File.join(app_root, "spec/requests/write_flow_spec.rb"))).to eq("cookie: rafelo_session\n")
          expect(File.read(File.join(app_root, "spec/support/authentication.rb"))).to eq("rafelo_session\n")
          expect(File.read(File.join(app_root, "spec/tasks/restore_spec.rb"))).to eq("ENV[\"RAFELO_DATABASE_ROLE\"]\n")
          expect(File.read(File.join(app_root, "lib/tasks/restore.rake"))).to eq("ENV[\"RAFELO_DATABASE_ROLE\"]\n")
          expect(File.read(File.join(app_root, "config/storage.yml"))).to eq("bucket: rafelo-production\n")
          expect(File.read(File.join(app_root, "package.json"))).to eq("{\"name\":\"rafelo\"}\n")
          expect(File.read(File.join(app_root, "package-lock.json"))).to eq("{\"name\":\"rafelo\"}\n")
          expect(File.read(File.join(app_root, ".devcontainer/compose.yaml"))).to eq("image: rafelo-devcontainer\n")
          expect(File.read(File.join(app_root, "Dockerfile"))).to eq("ARG RAFELO_NAME\n")

          _out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-version", "0.1.0",
            "--base-source", base_root, "--source", target_root, "--app-owned"
          )

          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "config/database.yml"))).to eq("role: smoke_shop_runtime\n")
          expect(File.read(File.join(app_root, "spec/config/database_roles_spec.rb"))).to eq("ENV[\"SMOKE_SHOP_DATABASE_ROLE\"]\n")
          expect(File.read(File.join(app_root, "spec/requests/write_flow_spec.rb"))).to eq("cookie: smoke_shop_session\n")
          expect(File.read(File.join(app_root, "spec/support/authentication.rb"))).to eq("smoke_shop_session\n")
          expect(File.read(File.join(app_root, "spec/tasks/restore_spec.rb"))).to eq("ENV[\"SMOKE_SHOP_DATABASE_ROLE\"]\n")
          expect(File.read(File.join(app_root, "lib/tasks/restore.rake"))).to eq("ENV[\"SMOKE_SHOP_DATABASE_ROLE\"]\n")
          expect(File.read(File.join(app_root, "config/storage.yml"))).to eq("bucket: smoke_shop-production\n")
          expect(File.read(File.join(app_root, "package.json"))).to eq("{\"name\":\"smoke_shop\"}\n")
          expect(File.read(File.join(app_root, "package-lock.json"))).to eq("{\"name\":\"smoke_shop\"}\n")
          expect(File.read(File.join(app_root, ".devcontainer/compose.yaml"))).to eq("image: smoke_shop-devcontainer\n")
          expect(File.read(File.join(app_root, "Dockerfile"))).to eq("ARG SMOKE_SHOP_NAME\n")
        end
      end
    end
  end


  it "never updates an engine guide the app owns" do
    base = {
      "engines/core/AGENTS.md" => "base guide\n",
      "engines/core/app/models/core_file.rb" => "base core\n"
    }
    target = base.merge(
      "engines/core/AGENTS.md" => "target guide\n",
      "engines/core/app/models/core_file.rb" => "target core\n"
    )
    local = base.merge("engines/core/AGENTS.md" => "local guide\n")

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(app_root, version: "0.1.0", files: local)

          _out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "engines/core/AGENTS.md"))).to eq("local guide\n")
          expect(File.read(File.join(app_root, "engines/core/app/models/core_file.rb"))).to eq("target core\n")
        end
      end
    end
  end

  it "does not add files the release payload does not ship" do
    base = { "engines/core/app/models/core_file.rb" => "base core\n" }
    target = base.merge(
      "engines/core/app/models/new_file.rb" => "new core\n",
      "spec/generators/unshipped_spec.rb" => "unshipped\n"
    )

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          File.write(
            File.join(target_root, "template", "payload.yml"),
            YAML.dump("paths" => [ { "source" => "engines/core" } ])
          )
          write_app(app_root, version: "0.1.0", files: base)

          _out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "engines/core/app/models/new_file.rb"))).to eq("new core\n")
          expect(File.exist?(File.join(app_root, "spec/generators/unshipped_spec.rb"))).to be(false)
        end
      end
    end
  end

  it "refuses a release whose payload exists but ships no paths" do
    files = { "engines/core/app/models/core_file.rb" => "base core\n" }

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: files)
          write_release(target_root, version: "0.2.0", files: files)
          File.write(File.join(target_root, "template", "payload.yml"), YAML.dump("paths" => []))
          write_app(app_root, version: "0.1.0", files: files)

          _out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root
          )

          expect(status).not_to be_success
          expect(err).to include("release payload has no paths")
        end
      end
    end
  end

  it "migrates only the exact generated new/edit props and controller shapes" do
    generated_new_props = <<~'RUBY'
      # frozen_string_literal: true

      module SmokeShop::Legacy
        class WidgetsNewProps < Rafelo::Core::PageProps
          def envelope
            {
              data: {
                createHref: context.urls.route(:legacy, :widgets),
                indexHref: context.urls.route(:legacy, :widgets)
              },
              meta: { formToken: Rafelo::Core::FormToken.issue(session_id: Rafelo::Core::Current.session&.id) },
              query: {},
              pagination: nil,
              can: {}
            }
          end
        end
      end
    RUBY
    generated_edit_props = <<~'RUBY'
      # frozen_string_literal: true

      module SmokeShop::Legacy
        class WidgetsEditProps < Rafelo::Core::PageProps
          def initialize(context:, id:)
            super(context: context)
            @id = id
          end

          def envelope
            {
              data: {
                widget: { id: @id, name: @id },
                updateHref: context.urls.route(:legacy, :widget, id: @id),
                showHref: context.urls.route(:legacy, :widget, id: @id)
              },
              meta: { formToken: Rafelo::Core::FormToken.issue(session_id: Rafelo::Core::Current.session&.id) },
              query: {},
              pagination: nil,
              can: {}
            }
          end
        end
      end
    RUBY
    generated_controller = <<~'RUBY'
      # frozen_string_literal: true

      module SmokeShop::Legacy
        class WidgetsController < Rafelo::Core::BaseController
          layout "application"

      def create
        authorize :widget, :create?, policy_class: SmokeShop::Legacy::WidgetPolicy
        form = SmokeShop::Legacy::WidgetForm.new(params.permit(:name, :token))
        back = page_context.urls.route(:legacy, :new_widget)
        if form.invalid?
          return redirect_after_write(back, errors: form.error_messages)
        end

        Rafelo::Core::IdempotencyClaim.call(
          self,
          token: form.token,
          payload: form.payload,
          back: back
        ) do |idempotency_key|
          created = gateway(SmokeShop::Legacy::WidgetsGateway).create(
            payload: form.payload, idempotency_key: idempotency_key
          )
          request.env["rafelo.audit.upstream_id"] = created.id.to_s if created.respond_to?(:id)
          redirect_after_write(page_context.urls.route(:legacy, :widgets), notice: "Created.")
        end
      rescue Rafelo::Core::ValidationFailed => error
        redirect_after_write(back, errors: form.translate(error.field_codes))
      rescue Rafelo::Core::ApplicationError => error
        raise unless error.code == "resource.conflict"

        redirect_after_write(back, errors: { "base" => I18n.t("core.errors.fields.conflict") })
      end
        end
      end
    RUBY
    irregular_edit_props = generated_edit_props
      .gsub("SmokeShop::Legacy", "SmokeShop::API")
      .gsub("Widgets", "Statuses")
      .gsub("widget:", "status:")
      .gsub(":widgets", ":statuses")
      .gsub(":widget", ":status")
      .gsub(":legacy", ":api")
    irregular_controller = generated_controller
      .gsub("SmokeShop::Legacy", "SmokeShop::API")
      .gsub("Widgets", "Statuses")
      .gsub("WidgetForm", "StatusForm")
      .gsub("WidgetPolicy", "StatusPolicy")
      .gsub("widgets", "statuses")
      .gsub("widget", "status")
      .gsub(":legacy", ":api")
    custom_new_props = generated_new_props
      .gsub("SmokeShop::Legacy", "SmokeShop::Custom")
      .gsub("WidgetsNewProps", "ThingsNewProps")
      .gsub(":legacy, :widgets", ":custom, :things")
      .sub("createHref: context.urls.route(:custom, :things)", "createHref: context.urls.route(:custom, :other)")
    custom_edit_props = generated_edit_props
      .gsub("SmokeShop::Legacy", "SmokeShop::Custom")
      .gsub("WidgetsEditProps", "ThingsEditProps")
      .gsub("widget:", "thing:")
      .gsub(":legacy, :widget", ":custom, :thing")
      .gsub("thing:", "gadget:")
    custom_controller = generated_controller
      .gsub("SmokeShop::Legacy", "SmokeShop::Custom")
      .gsub("Widgets", "Things")
      .gsub("WidgetForm", "ThingForm")
      .gsub("WidgetPolicy", "ThingPolicy")
      .gsub("widgets", "things")
      .gsub("widget", "thing")
      .gsub(":legacy", ":custom")
      .sub("def create\n", "def create\n  head :ok\n")
    evil_props = generated_new_props
      .gsub("SmokeShop::Legacy", "Evil::Legacy")
      .gsub("WidgetsNewProps", "GadgetsNewProps")
      .gsub(":legacy, :widgets", ":legacy, :gadgets")
    sku_props = generated_new_props
      .gsub("SmokeShop::Legacy", "SmokeShop::SKU")
      .gsub(":legacy, :widgets", ":sku, :widgets")
    abc_props = generated_new_props
      .gsub("SmokeShop::Legacy", "SmokeShop::ABC")
      .gsub(":legacy, :widgets", ":abc, :widgets")
    wrong_props = generated_new_props
      .gsub("SmokeShop::Legacy", "SmokeShop::Wrong")
      .gsub(":legacy, :widgets", ":wrong, :widgets")
    base = {
      "config/application.rb" =>
        "# frozen_string_literal: true\n\nmodule SmokeShop\n  class Application < Rails::Application\n  end\n\n  ActiveSupport::Inflector.inflections(:en) do |inflect|\n    inflect.acronym \"API\"\n  end\nend\n",
      "config/initializers/company_inflections.rb" =>
        "# frozen_string_literal: true\n# inflect.acronym \"WRONG\"\n\nActiveSupport::Inflector.inflections(:en) do |inflect|\n  inflect.acronym \"SKU\"\nend\n",
      "config/initializers/broken_inflections.rb" =>
        "raise \"this initializer needs a booted app\"\n",
      "engines/legacy/config/initializers/inflections.rb" =>
        "# frozen_string_literal: true\n\nActiveSupport::Inflector.inflections(:en) do |inflect|\n  inflect.acronym \"ABC\"\nend\n",
      "engines/legacy/app/props/smoke_shop/legacy/widgets_new_props.rb" => generated_new_props,
      "engines/legacy/app/props/smoke_shop/legacy/widgets_edit_props.rb" => generated_edit_props,
      "engines/legacy/app/props/smoke_shop/api/statuses_edit_props.rb" => irregular_edit_props,
      "engines/legacy/app/props/smoke_shop/legacy/gadgets_new_props.rb" => evil_props,
      "engines/legacy/app/props/smoke_shop/sku/widgets_new_props.rb" => sku_props,
      "engines/legacy/app/props/smoke_shop/abc/widgets_new_props.rb" => abc_props,
      "engines/legacy/app/props/smoke_shop/wrong/widgets_new_props.rb" => wrong_props,
      "engines/legacy/app/controllers/smoke_shop/legacy/widgets_controller.rb" => generated_controller,
      "engines/legacy/app/controllers/smoke_shop/api/statuses_controller.rb" => irregular_controller,
      "engines/custom/app/props/smoke_shop/custom/things_new_props.rb" => custom_new_props,
      "engines/custom/app/props/smoke_shop/custom/things_edit_props.rb" => custom_edit_props,
      "engines/custom/app/controllers/smoke_shop/custom/things_controller.rb" => custom_controller
    }
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: base)
          write_app(app_root, version: "0.1.0", files: base)

          _out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root,
                                         "--source", target_root, "--migrate-generated")

          expect(status).to be_success, err
          props = File.read(File.join(app_root, "engines/legacy/app/props/smoke_shop/legacy/widgets_new_props.rb"))
          expect(props).to include("context.session_id")
          edit_props = File.read(File.join(app_root, "engines/legacy/app/props/smoke_shop/legacy/widgets_edit_props.rb"))
          expect(edit_props).to include("context.session_id")
          irregular = File.read(File.join(app_root, "engines/legacy/app/props/smoke_shop/api/statuses_edit_props.rb"))
          expect(irregular).to include("context.session_id")
          irregular_controller_file = File.read(File.join(app_root, "engines/legacy/app/controllers/smoke_shop/api/statuses_controller.rb"))
          expect(irregular_controller_file).to include('name: "legacy/write"')
          controller = File.read(File.join(app_root, "engines/legacy/app/controllers/smoke_shop/legacy/widgets_controller.rb"))
          expect(controller).to include('throttle to: 30, within: 1.minute, only: %i[create], name: "legacy/write"')
          custom_props = File.read(File.join(app_root, "engines/custom/app/props/smoke_shop/custom/things_new_props.rb"))
          expect(custom_props).to eq(custom_new_props)
          custom_edit = File.read(File.join(app_root, "engines/custom/app/props/smoke_shop/custom/things_edit_props.rb"))
          expect(custom_edit).to eq(custom_edit_props)
          custom_controller_file = File.read(File.join(app_root, "engines/custom/app/controllers/smoke_shop/custom/things_controller.rb"))
          expect(custom_controller_file).to eq(custom_controller)
          evil = File.read(File.join(app_root, "engines/legacy/app/props/smoke_shop/legacy/gadgets_new_props.rb"))
          expect(evil).to eq(evil_props)
          sku = File.read(File.join(app_root, "engines/legacy/app/props/smoke_shop/sku/widgets_new_props.rb"))
          expect(sku).to include("context.session_id")
          abc = File.read(File.join(app_root, "engines/legacy/app/props/smoke_shop/abc/widgets_new_props.rb"))
          expect(abc).to include("context.session_id")
          wrong = File.read(File.join(app_root, "engines/legacy/app/props/smoke_shop/wrong/widgets_new_props.rb"))
          expect(wrong).to include("context.session_id")
        end
      end
    end
  end

  it "migrates the generated page slice from the design_system barrel to component imports" do
    generated_page = <<~'TSX'
      import type { LayoutName } from "@core/contracts/layout.types";
      import { Link, type Href } from "@design_system/public";
      import { WidgetsNewScreen } from "@legacy/screens/widgets/new_screen";
      import { pageSchema } from "./new.schema";

      export default function WidgetNew(props: Record<string, unknown>) {
        const page = pageSchema.parse(props);
        return <WidgetsNewScreen {...page.data} />;
      }
    TSX
    generated_container = <<~'TSX'
      import { Button, Link, focusFirstError, type Href } from "@design_system/public";
      import { WidgetForm } from "@legacy/components/widgets/form";
      import { useForm } from "@inertiajs/react";

      export function WidgetNewContainer() { return null; }
    TSX
    generated_list = <<~'TSX'
      import { EmptyState } from "@design_system/public";

      export function WidgetsList() { return null; }
    TSX
    unknown_import = <<~'TSX'
      import { CustomThing } from "@design_system/public";

      export function Custom() { return null; }
    TSX
    hand_written = <<~'TSX'
      import { Icon, Link } from "@design_system/public";

      export function HandWritten() { return null; }
    TSX
    app_hand_written = <<~'TSX'
      import { Link } from "@design_system/public";

      export function AppHandWritten() { return null; }
    TSX
    customized_generated = <<~'TSX'
      import { Icon } from "@design_system/icon";
      import { Link, type Href } from "@design_system/public";

      export function Customized() { return null; }
    TSX
    files = {
      "engines/core/app/models/core_file.rb" => "core\n",
      "engines/legacy/app/frontend/pages/widgets/new.tsx" => generated_page,
      "engines/legacy/app/frontend/containers/widgets/new_container.tsx" => generated_container,
      "engines/legacy/app/frontend/components/widgets/list.tsx" => generated_list,
      "engines/legacy/app/frontend/components/widgets/custom.tsx" => unknown_import,
      "engines/legacy/app/frontend/components/widgets/hand_written.tsx" => hand_written,
      "engines/legacy/app/frontend/components/widgets/customized.tsx" => customized_generated,
      "app/frontend/pages/home/index.tsx" => app_hand_written
    }
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: files)
          write_release(target_root, version: "0.2.0", files: files)
          write_app(app_root, version: "0.1.0", files: files)

          _out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root,
                                         "--source", target_root, "--migrate-generated")

          expect(status).to be_success, err
          page = File.read(File.join(app_root, "engines/legacy/app/frontend/pages/widgets/new.tsx"))
          expect(page).to include(
            "import type { LayoutName } from \"@core/contracts/layout.types\";\n" \
            "import type { Href } from \"@design_system/safe_url\";\n\n" \
            "import { Link } from \"@design_system/link\";\n" \
            "import { WidgetsNewScreen } from \"@legacy/screens/widgets/new_screen\";"
          )
          expect(page).not_to include("@design_system/public")

          container = File.read(
            File.join(app_root, "engines/legacy/app/frontend/containers/widgets/new_container.tsx")
          )
          expect(container).to include(
            "import type { Href } from \"@design_system/safe_url\";\n\n" \
            "import { Button } from \"@design_system/button\";\n" \
            "import { focusFirstError } from \"@design_system/focus_first_error\";\n" \
            "import { Link } from \"@design_system/link\";\n"
          )
          expect(container).not_to include("@design_system/public")

          list = File.read(File.join(app_root, "engines/legacy/app/frontend/components/widgets/list.tsx"))
          expect(list).to eq("import { EmptyState } from \"@design_system/empty_state\";\n\n" \
                             "export function WidgetsList() { return null; }\n")

          custom = File.read(File.join(app_root, "engines/legacy/app/frontend/components/widgets/custom.tsx"))
          expect(custom).to eq(unknown_import)
          hand = File.read(File.join(app_root, "engines/legacy/app/frontend/components/widgets/hand_written.tsx"))
          expect(hand).to eq(hand_written)
          customized = File.read(File.join(app_root, "engines/legacy/app/frontend/components/widgets/customized.tsx"))
          expect(customized).to eq(customized_generated)
          home = File.read(File.join(app_root, "app/frontend/pages/home/index.tsx"))
          expect(home).to eq(app_hand_written)
        end
      end
    end
  end

  it "keeps a bootstrapped updater that already matches the target release" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "engines/core/app/models/core_file.rb" => "base\n" })
          write_release(
            target_root,
            version: "0.2.0",
            files: {
              "engines/core/app/models/core_file.rb" => "target\n",
              "bin/kernel_update" => "#!/usr/bin/env ruby\nputs :target\n"
            }
          )
          write_app(
            app_root,
            version: "0.1.0",
            files: {
              "engines/core/app/models/core_file.rb" => "base\n",
              "bin/kernel_update" => "#!/usr/bin/env ruby\nputs :target\n"
            }
          )

          _out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "bin/kernel_update"))).to include(":target")
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
        end
      end
    end
  end


  it "updates the adopter .github from the payload directory" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(
            base_root,
            version: "0.1.0",
            files: {
              "template/.github/workflows/ci.yml" => "name: base\n",
              "config/budgets.yml" => "max: 1\n"
            }
          )
          write_release(
            target_root,
            version: "0.2.0",
            files: {
              "template/.github/workflows/ci.yml" => "name: target\n",
              "config/budgets.yml" => "max: 1\n"
            }
          )
          write_app(
            app_root,
            version: "0.1.0",
            files: {
              ".github/workflows/ci.yml" => "name: base\n",
              "config/budgets.yml" => "max: 1\n"
            }
          )

          _out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

          expect(status).to be_success, err
          expect(File.read(File.join(app_root, ".github/workflows/ci.yml"))).to eq("name: target\n")
        end
      end
    end
  end

  it "marks an add/add conflict and refuses --continue until it is resolved" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "config/budgets.yml" => "max: 1\n" })
          write_release(
            target_root,
            version: "0.2.0",
            files: { "config/budgets.yml" => "max: 1\n", "config/errors.yml" => "{}\n" }
          )
          write_app(
            app_root,
            version: "0.1.0",
            files: { "config/budgets.yml" => "max: 1\n", "config/errors.yml" => "local: true\n" }
          )

          _out, _err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)
          expect(status.exitstatus).to eq(1)
          expect(File.read(File.join(app_root, "config/errors.yml"))).to include("<<<<<<<")

          _out, _err, status = run_update("0.2.0", "--root", app_root, "--continue")
          expect(status.exitstatus).to eq(2)

          File.write(File.join(app_root, "config/errors.yml"), "{}\n")
          _out, err, status = run_update("0.2.0", "--root", app_root, "--continue")
          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
        end
      end
    end
  end

  it "treats a multi-hunk conflict as a conflict, not an updater failure" do
    base = { "config/errors.yml" => "one: 1\nkeep1: 1\nkeep2: 1\nkeep3: 1\ntwo: 2\n" }
    target = { "config/errors.yml" => "one: 5\nkeep1: 1\nkeep2: 1\nkeep3: 1\ntwo: 6\n" }
    local = { "config/errors.yml" => "one: 3\nkeep1: 1\nkeep2: 1\nkeep3: 1\ntwo: 4\n" }

    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base)
          write_release(target_root, version: "0.2.0", files: target)
          write_app(app_root, version: "0.1.0", files: local)

          _out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

          expect(status.exitstatus).to eq(1), err
          expect(err).not_to include("git merge-file failed")
          expect(File.read(File.join(app_root, "config/errors.yml")))
            .to include("<<<<<<<", "one: 3", "one: 5", "two: 4", "two: 6")
        end
      end
    end
  end

  it "marks a delete/modify conflict and refuses --continue until the person decides" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "config/errors.yml" => "{}\n" })
          write_release(target_root, version: "0.2.0", files: {})
          write_app(app_root, version: "0.1.0", files: { "config/errors.yml" => "local: true\n" })

          _out, _err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)
          expect(status.exitstatus).to eq(1)
          expect(File.read(File.join(app_root, "config/errors.yml"))).to include("<<<<<<<")

          _out, _err, status = run_update("0.2.0", "--root", app_root, "--continue")
          expect(status.exitstatus).to eq(2)

          FileUtils.rm_f(File.join(app_root, "config/errors.yml"))
          _out, err, status = run_update("0.2.0", "--root", app_root, "--continue")
          expect(status).to be_success, err
        end
      end
    end
  end


  it "writes a sidecar for binary add/add and delete/modify conflicts" do
    cases = [
      [ { "config/errors.yml" => "max: 1\n" },
        { "config/errors.yml" => "max: 1\n", "config/budgets.yml" => "PNG\x00target" },
        { "config/errors.yml" => "max: 1\n", "config/budgets.yml" => "PNG\x00local" } ],
      [ { "config/budgets.yml" => "PNG\x00base" },
        {},
        { "config/budgets.yml" => "PNG\x00local" } ]
    ]

    cases.each do |base, target, local|
      Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
        Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
          Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
            write_release(base_root, version: "0.1.0", files: base)
            write_release(target_root, version: "0.2.0", files: target)
            write_app(app_root, version: "0.1.0", files: local)

            _out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)

            expect(status.exitstatus).to eq(1)
            expect(err).to include("--continue")
            expect(err).not_to include("--include")
            expect(File.exist?(File.join(app_root, "config/budgets.yml.conflict"))).to be(true), base.inspect
            expect(File.read(File.join(app_root, "config/budgets.yml"))).not_to include("<<<<<<<") if local.key?("config/budgets.yml")
          end
        end
      end
    end
  end

  it "finds an included design_system conflict on --continue without repeating --include" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "engines/design_system/forms/button.tsx" => "base\n" })
          write_release(target_root, version: "0.2.0", files: { "engines/design_system/forms/button.tsx" => "target\n" })
          write_app(app_root, version: "0.1.0", files: { "engines/design_system/forms/button.tsx" => "local\n" })

          _out, _err, status = run_update(
            "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root,
            "--include", "design_system/forms"
          )
          expect(status.exitstatus).to eq(1)

          _out, _err, status = run_update("0.2.0", "--root", app_root, "--continue")
          expect(status.exitstatus).to eq(2)
        end
      end
    end
  end

  it "leaves conflicts marked and updates KERNEL_VERSION only after --continue" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "config/budgets.yml" => "max: 1\n" })
          write_release(target_root, version: "0.2.0", files: { "config/budgets.yml" => "max: 3\n" })
          write_app(app_root, version: "0.1.0", files: { "config/budgets.yml" => "max: 2\n" })

          _out, _err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)
          expect(status.exitstatus).to eq(1)
          expect(File.read(File.join(app_root, "config/budgets.yml"))).to include("<<<<<<<")
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.1.0\n")

          _out, _err, status = run_update("0.2.0", "--root", app_root, "--continue")
          expect(status.exitstatus).to eq(2)

          File.write(File.join(app_root, "config/budgets.yml"), "max: 2\n")
          _out, err, status = run_update("0.2.0", "--root", app_root, "--continue")
          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
        end
      end
    end
  end

  it "still blocks --continue when a person leaves a partial conflict marker" do
    [
      "<<<<<<< local\nmax: 2\n",
      "max: 2\n>>>>>>> target\n",
      "<<<<<<< local\nmax: 2\n=======\n",
      "max: 2\n=======\n>>>>>>> target\n"
    ].each do |partial|
      Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
        Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
          Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
            write_release(base_root, version: "0.1.0", files: { "config/budgets.yml" => "max: 1\n" })
            write_release(target_root, version: "0.2.0", files: { "config/budgets.yml" => "max: 3\n" })
            write_app(app_root, version: "0.1.0", files: { "config/budgets.yml" => "max: 2\n" })

            _out, _err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)
            expect(status.exitstatus).to eq(1)

            File.write(File.join(app_root, "config/budgets.yml"), partial)
            _out, err, status = run_update("0.2.0", "--root", app_root, "--continue")
            expect(status.exitstatus).to eq(2), "expected a partial marker to block: #{partial.inspect}"
            expect(err).to include("conflict markers")
            expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.1.0\n")
          end
        end
      end
    end
  end

  it "ignores a lone setext separator when --continue checks for conflicts" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "config/budgets.yml" => "max: 1\n" })
          write_release(target_root, version: "0.2.0", files: { "config/budgets.yml" => "max: 3\n" })
          write_app(
            app_root,
            version: "0.1.0",
            files: {
              "config/budgets.yml" => "max: 2\n",
              "docs/notes.md" => "Adopter notes\n=============\n"
            }
          )

          _out, _err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)
          expect(status.exitstatus).to eq(1)

          File.write(File.join(app_root, "config/budgets.yml"), "max: 2\n")
          _out, err, status = run_update("0.2.0", "--root", app_root, "--continue")
          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
        end
      end
    end
  end

  it "ignores conflict-like text in built frontend assets on --continue" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: { "config/budgets.yml" => "max: 1\n" })
          write_release(target_root, version: "0.2.0", files: { "config/budgets.yml" => "max: 3\n" })
          write_app(
            app_root,
            version: "0.1.0",
            files: {
              "config/budgets.yml" => "max: 2\n",
              "public/vite/assets/app.js" => "const a = 1;\n<<<<<<< local\n=======\n>>>>>>> target\n"
            }
          )

          _out, _err, status = run_update("0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root)
          expect(status.exitstatus).to eq(1)

          File.write(File.join(app_root, "config/budgets.yml"), "max: 2\n")
          _out, err, status = run_update("0.2.0", "--root", app_root, "--continue")
          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "KERNEL_VERSION"))).to eq("0.2.0\n")
        end
      end
    end
  end

  it "updates a design_system folder only when --include names it" do
    Dir.mktmpdir("rafelo-kernel-base-") do |base_root|
      Dir.mktmpdir("rafelo-kernel-target-") do |target_root|
        Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
          write_release(base_root, version: "0.1.0", files: base_files)
          write_release(target_root, version: "0.2.0", files: target_files)
          write_app(app_root, version: "0.1.0", files: local_files(base_files))

          _out, err, status = run_update(
            "0.2.0", "--root", app_root, "--base-source", base_root, "--source", target_root,
            "--include", "design_system/forms"
          )

          expect(status).to be_success, err
          expect(File.read(File.join(app_root, "engines/design_system/forms/button.tsx"))).to eq("forms target\n")
          expect(File.read(File.join(app_root, "engines/design_system/tables/table.tsx"))).to eq("tables base\n")
        end
      end
    end
  end

  # #1585: a corrupt release archive is a named updater error, not a Ruby
  # backtrace from `system(..., exception: true)`.
  it "wraps a corrupt release archive in the updater error" do
    Dir.mktmpdir("rafelo-kernel-workspace-") do |workspace|
      allow(URI).to receive(:open).and_yield(StringIO.new("not a tar archive\n"))

      expect { KernelUpdate::Release.new(version: "0.2.0", workspace: workspace) }
        .to raise_error(KernelUpdate::Error, /release v0\.2\.0 could not be unpacked/)
    end
  end

  # #1585: the release payload is metadata the updater parses; a broken YAML
  # file is the same class as a broken archive and gets the same named error.
  it "wraps an unreadable release payload in the updater error" do
    Dir.mktmpdir("rafelo-kernel-workspace-") do |workspace|
      source = File.join(workspace, "source")
      FileUtils.mkdir_p(File.join(source, "template"))
      File.write(File.join(source, "VERSION"), "0.2.0\n")
      File.write(File.join(source, "template", "payload.yml"), "paths: [\n")

      expect { KernelUpdate::Release.new(version: "0.2.0", source: source, workspace: workspace) }
        .to raise_error(KernelUpdate::Error, /unreadable payload/)
    end
  end

  it "refuses a missing version, a missing release and a version mismatch" do
    Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
      write_app(app_root, version: "0.1.0", files: {})

      _out, err, status = run_update("--root", app_root)
      expect(status.exitstatus).to eq(2)
      expect(err).to include("VERSION is required")

      _out, err, status = run_update("0.2.0", "--root", app_root, "--base-source", "/does/not/exist", "--source", app_root)
      expect(status.exitstatus).to eq(2)
      expect(err).to include("release source is missing")

      _out, err, status = run_update("9.9.9", "--root", app_root, "--base-source", app_root, "--source", app_root)
      expect(status.exitstatus).to eq(2)
      expect(err).to include("expected v9.9.9")
    end
  end

  it "refuses an include outside design_system" do
    Dir.mktmpdir("rafelo-kernel-app-") do |app_root|
      write_app(app_root, version: "0.1.0", files: {})

      _out, err, status = run_update("0.2.0", "--root", app_root, "--include", "../core")
      expect(status.exitstatus).to eq(2)
      expect(err).to include("--include must be design_system")
    end
  end
end
