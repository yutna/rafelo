# frozen_string_literal: true

require "rails_helper"
require "yaml"

# The test and gate lanes both save the check-result cache. actions/cache
# keeps one entry per key, so a key shared by two jobs drops the second job's
# marker (#1553). Each lane names github.job, so the two evaluated keys differ
# while the restore prefix stays shared.
RSpec.describe "check-result cache keys in CI" do
  def cache_step(job)
    job.fetch("steps").find do |step|
      step["with"].is_a?(Hash) && step["with"]["path"] == "tmp/check-cache"
    end
  end

  %w[.github/workflows/ci.yml template/.github/workflows/ci.yml].each do |path|
    describe path do
      let(:jobs) { YAML.safe_load_file(Rails.root.join(path), aliases: true).fetch("jobs") }

      it "gives the test and gate lanes their own key dimension" do
        test_key = cache_step(jobs.fetch("test")).fetch("with").fetch("key")
        gate_key = cache_step(jobs.fetch("gate")).fetch("with").fetch("key")

        aggregate_failures do
          expect(test_key).to include("${{ github.job }}")
          expect(gate_key).to include("${{ github.job }}")
          expect(test_key).to include("${{ github.run_id }}")
          expect(gate_key).to include("${{ github.run_id }}")
        end
      end

      it "keeps one shared restore prefix so either lane can warm the other" do
        test_restore = cache_step(jobs.fetch("test")).fetch("with").fetch("restore-keys")
        gate_restore = cache_step(jobs.fetch("gate")).fetch("with").fetch("restore-keys")

        aggregate_failures do
          expect(test_restore).to eq(gate_restore)
          expect(test_restore).not_to include("github.job")
        end
      end
    end
  end
end
