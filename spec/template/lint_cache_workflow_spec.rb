# frozen_string_literal: true

require "rails_helper"
require "fileutils"
require "json"
require "open3"
require "tmpdir"
require "yaml"

# 09_enforcement.md (lint performance): ESLint and Prettier keep their caches
# between CI runs, keyed by the files that change what they read. A miss only
# means the next run lints everything again. actions/checkout gives every file
# a fresh mtime, so the cache must key on content to survive it (#1167); the
# lanes that write the caches are job-suffixed so each saves its own entry, and
# the restore prefix stays shared.
RSpec.describe "Lint caches in CI" do
  WORKFLOW_PATHS = %w[.github/workflows/ci.yml template/.github/workflows/ci.yml].freeze
  CACHE_STEP = "Prepare ESLint and Prettier caches"
  LANES = %w[lint gate test examples-removable].freeze

  def job_steps(path, job)
    YAML.safe_load_file(Rails.root.join(path), aliases: true)
      .fetch("jobs").fetch(job).fetch("steps")
  end

  def cache_step(path, job)
    job_steps(path, job).find { |candidate| candidate["name"] == CACHE_STEP }
  end

  def lint_cache_inputs(root = Rails.root)
    Open3.capture2e(
      "node", Rails.root.join("spec/support/lint_cache_inputs.mjs").to_s, "--root", root.to_s
    )
  end

  WORKFLOW_PATHS.each do |path|
    describe path do
      it "caches the whole ESLint directory in every lane that writes it" do
        LANES.each do |job|
          step = cache_step(path, job)
          expect(step).not_to be_nil, "#{job} has no #{CACHE_STEP} step"

          aggregate_failures do
            expect(step.fetch("uses")).to match(%r{\Aactions/cache@[0-9a-f]{40}\z})
            expect(step.dig("with", "path")).to include("tmp/cache/eslint", "tmp/cache/prettier")
            expect(step.dig("with", "path")).not_to include("tmp/cache/eslint/root")
          end
        end
      end

      it "gives each lane its own key and one shared restore prefix" do
        keys = LANES.map { |job| cache_step(path, job).dig("with", "key") }
        restores = LANES.map { |job| cache_step(path, job).dig("with", "restore-keys") }
        hashes = LANES.map { |job| cache_step(path, job).dig("env", "LINT_HASH") }

        aggregate_failures do
          keys.each { |key| expect(key).to include("${{ env.LINT_HASH }}", "${{ github.job }}") }
          expect(restores.uniq.length).to eq(1)
          expect(restores.first).to include("lint-${{ runner.os }}-${{ env.LINT_HASH }}-")
          expect(restores.first).not_to include("github.job")
          expect(hashes.uniq.length).to eq(1)
        end
      end

      it "keys the cache on the lint configuration" do
        LANES.each do |job|
          expect(cache_step(path, job).dig("env", "LINT_HASH")).to include(
            "package-lock.json", "package.json", "eslint.config.mjs",
            "script/ci/eslint/rafelo.mjs", "script/ci/skip_forms.json",
            ".prettierrc.json", ".prettierignore"
          )
        end
      end

      it "keys the cache on every file the local rules read at load time" do
        output, status = lint_cache_inputs
        expect(status).to be_success, output

        paths = JSON.parse(output).fetch("inputs")
        expect(paths).not_to be_empty
        LANES.each do |job|
          expect(cache_step(path, job).dig("env", "LINT_HASH")).to include(*paths)
        end
      end

      it "keys the cache on the Tailwind CSS the lint rules read" do
        LANES.each do |job|
          expect(cache_step(path, job).dig("env", "LINT_HASH")).to include(
            "app/frontend/styles/application.css",
            "engines/design_system/app/frontend/theme.css"
          )
        end
      end

      it "keys the cache on the TypeScript projects the rules read" do
        LANES.each do |job|
          expect(cache_step(path, job).dig("env", "LINT_HASH")).to include(
            "tsconfig*.json", "engines/*/tsconfig.json", "app/frontend/tsconfig.json"
          )
        end
      end

      it "restores the cache before the lint steps" do
        names = job_steps(path, "lint").map { |step| step["name"] }

        expect(names.index(CACHE_STEP)).to be < names.index("Lint - ESLint and Prettier")
        expect(names.index(CACHE_STEP)).to be < names.index("Lint - Prettier")
      end
    end
  end

  it "uses one lint input list in every lane and workflow" do
    hashes = WORKFLOW_PATHS.flat_map do |path|
      LANES.map { |job| cache_step(path, job).dig("env", "LINT_HASH") }
    end

    expect(hashes.uniq.length).to eq(1)
  end

  it "derives every read shape a local rule may use" do
    Dir.mktmpdir("lint-inputs-") do |dir|
      root = Pathname.new(dir)
      rules = root.join("script/ci/eslint")
      FileUtils.mkdir_p(rules)
      File.write(root.join("eslint.config.mjs"), <<~JS)
        import extra from "./script/ci/eslint/extra_rule.mjs";
        export default [ extra ];
      JS
      File.write(rules.join("extra_rule.mjs"), <<~JS)
        import { readFileSync } from "node:fs";
        import { join } from "node:path";

        const forms = JSON.parse(readFileSync(new URL("../extra_forms.json", import.meta.url), "utf8"));
        const template = JSON.parse(readFileSync(new URL(`../template.json`, import.meta.url), "utf8"));
        const joined = JSON.parse(readFileSync(join(import.meta.dirname, "../joined.json"), "utf8"));
        const alias = new URL("../aliased.json", import.meta.url);
        const aliased = JSON.parse(readFileSync(alias, "utf8"));
        export { forms, template, joined, aliased };
      JS
      %w[extra_forms template joined aliased].each do |name|
        File.write(root.join("script/ci/#{name}.json"), "{}")
      end

      output, status = lint_cache_inputs(root)
      expect(status).to be_success, output
      expect(JSON.parse(output).fetch("inputs")).to contain_exactly(
        "script/ci/extra_forms.json",
        "script/ci/template.json",
        "script/ci/joined.json",
        "script/ci/aliased.json",
        "script/ci/eslint/extra_rule.mjs"
      )
    end
  end

  it "includes imported local rule modules without a file read" do
    Dir.mktmpdir("lint-inputs-") do |dir|
      root = Pathname.new(dir)
      rules = root.join("script/ci/eslint")
      FileUtils.mkdir_p(rules)
      File.write(root.join("eslint.config.mjs"), <<~JS)
        import rafelo from "./script/ci/eslint/rafelo.mjs";
        import extra from "./script/ci/eslint/extra_rule.mjs";
        export default [ rafelo, extra ];
      JS
      File.write(rules.join("rafelo.mjs"), "export default [];\n")
      File.write(rules.join("extra_rule.mjs"), <<~JS)
        import nested from "./nested_rule.mjs";
        export default nested;
      JS
      File.write(rules.join("nested_rule.mjs"), "export default {};\n")

      output, status = lint_cache_inputs(root)
      expect(status).to be_success, output
      expect(JSON.parse(output).fetch("inputs")).to contain_exactly(
        "script/ci/eslint/rafelo.mjs",
        "script/ci/eslint/extra_rule.mjs",
        "script/ci/eslint/nested_rule.mjs"
      )
    end
  end

  it "resolves aliased and shadowed bindings to their own declarations" do
    Dir.mktmpdir("lint-inputs-") do |dir|
      root = Pathname.new(dir)
      rules = root.join("script/ci/eslint")
      FileUtils.mkdir_p(rules)
      File.write(root.join("eslint.config.mjs"), <<~JS)
        import extra from "./script/ci/eslint/extra_rule.mjs";
        export default [ extra ];
      JS
      File.write(rules.join("extra_rule.mjs"), <<~JS)
        import { readFileSync as read } from "node:fs";
        import * as fs from "node:fs";
        import * as path from "node:path";
        import { join as pathJoin } from "node:path";

        function first() {
          const input = new URL("../first.json", import.meta.url);
          return read(input, "utf8");
        }
        function second() {
          const input = new URL("../second.json", import.meta.url);
          return read(input, "utf8");
        }
        const joined = read(pathJoin(import.meta.dirname, "../third.json"), "utf8");
        const { readFileSync: destructuredRead } = fs;
        const copied = read;
        const fourth = destructuredRead(new URL("../fourth.json", import.meta.url), "utf8");
        const fifth = copied(new URL("../fifth.json", import.meta.url), "utf8");
        const { join: destructuredJoin } = path;
        const sixth = read(destructuredJoin(import.meta.dirname, "../sixth.json"), "utf8");
        function readFileSync() { return "not a read"; }
        const ignored = readFileSync();
        export { first, second, joined, fourth, fifth, sixth, ignored };
      JS
      %w[first second third fourth fifth sixth].each do |name|
        File.write(root.join("script/ci/#{name}.json"), "{}")
      end

      output, status = lint_cache_inputs(root)
      expect(status).to be_success, output
      expect(JSON.parse(output).fetch("inputs")).to contain_exactly(
        "script/ci/first.json",
        "script/ci/second.json",
        "script/ci/third.json",
        "script/ci/fourth.json",
        "script/ci/fifth.json",
        "script/ci/sixth.json",
        "script/ci/eslint/extra_rule.mjs"
      )
    end
  end

  it "fails on a read shape it cannot resolve" do
    Dir.mktmpdir("lint-inputs-") do |dir|
      root = Pathname.new(dir)
      rules = root.join("script/ci/eslint")
      FileUtils.mkdir_p(rules)
      File.write(root.join("eslint.config.mjs"), <<~JS)
        import extra from "./script/ci/eslint/extra_rule.mjs";
        export default [ extra ];
      JS
      File.write(rules.join("extra_rule.mjs"), <<~JS)
        import { readFileSync } from "node:fs";

        export const forms = readFileSync(process.env.FORMS, "utf8");
      JS

      output, status = lint_cache_inputs(root)
      expect(status).not_to be_success
      expect(output).to include("cannot resolve the readFileSync argument")
    end
  end

  it "runs ESLint and Prettier with the content cache strategy" do
    scripts = JSON.parse(File.read(Rails.root.join("package.json"))).fetch("scripts")
    check = File.read(Rails.root.join("bin/check"))

    aggregate_failures do
      expect(scripts.fetch("lint")).to include(
        "--cache", "--cache-strategy content", "--cache-location tmp/cache/eslint/root/"
      )
      expect(scripts.fetch("format:check")).to include(
        "--cache", "--cache-strategy content", "--cache-location tmp/cache/prettier/"
      )
      expect(check).to include("eslint --cache --cache-strategy content --cache-location tmp/cache/eslint/")
      expect(check).to include(
        "prettier --check --cache --cache-strategy content --cache-location tmp/cache/prettier/"
      )
    end
  end
end
