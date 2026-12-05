# frozen_string_literal: true

require "rails_helper"
require "json"
require "yaml"

# ESLint and Prettier cache by file mtime by default, and actions/checkout
# gives every file a fresh mtime, so a restored lint cache must key on content
# to survive a fresh checkout (#1167). bin/check's per-engine caches live under
# tmp/cache/eslint/<engine>, so the CI cache covers the parent directory and
# the test lane, which runs bin/check, restores it too.
RSpec.describe "lint caches in CI" do
  def lint_cache_step(job)
    job.fetch("steps").find do |step|
      step["with"].is_a?(Hash) && step["with"]["path"].to_s.include?("tmp/cache/eslint")
    end
  end

  describe "the local commands" do
    let(:scripts) { JSON.parse(File.read(Rails.root.join("package.json"))).fetch("scripts") }
    let(:check) { File.read(Rails.root.join("bin/check")) }

    it "runs ESLint and Prettier with the content cache strategy" do
      aggregate_failures do
        expect(scripts.fetch("lint")).to include("--cache-strategy content")
        expect(scripts.fetch("format:check")).to include("--cache-strategy content")
        expect(check).to include("eslint --cache --cache-strategy content --cache-location tmp/cache/eslint/")
        expect(check).to include(
          "prettier --check --cache --cache-strategy content --cache-location tmp/cache/prettier/"
        )
      end
    end
  end

  %w[.github/workflows/ci.yml template/.github/workflows/ci.yml].each do |path|
    describe path do
      let(:jobs) { YAML.safe_load_file(Rails.root.join(path), aliases: true).fetch("jobs") }

      it "caches the whole ESLint directory in every lane that writes it" do
        %w[lint gate test].each do |name|
          step = lint_cache_step(jobs.fetch(name))
          expect(step).not_to be_nil, "#{name} has no ESLint cache step"

          aggregate_failures do
            expect(step.fetch("with").fetch("path")).not_to include("tmp/cache/eslint/root")
            expect(step.fetch("with").fetch("path")).to include("tmp/cache/prettier")
            expect(step.fetch("with").fetch("key")).to include("${{ github.job }}")
          end
        end
      end

      it "shares one restore prefix so any lane can warm the others" do
        restores = %w[lint gate test].map do |name|
          lint_cache_step(jobs.fetch(name)).fetch("with").fetch("restore-keys")
        end

        expect(restores.uniq.length).to eq(1)
      end
    end
  end
end
