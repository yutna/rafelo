# frozen_string_literal: true

require "rails_helper"
require "json"
require "yaml"

# WF-03: the aggregator invariant runs in the `guards` job, and a plan that
# requires status checks must require that job. Otherwise a pull request can
# drop `ci-ok`'s `if: always()` and still merge with the invariant skipped
# (#1564).
RSpec.describe "Required status check exports" do
  EXPORTS = %w[
    .github/rulesets/main.json
    template/.github/rulesets/main.json
    template/.github/rulesets/main-full.json
  ].freeze

  def required_contexts(path)
    ruleset = JSON.parse(Rails.root.join(path).read)
    rule = ruleset.fetch("rules").find { |candidate| candidate["type"] == "required_status_checks" }

    rule.fetch("parameters").fetch("required_status_checks").map { |check| check.fetch("context") }
  end

  def guard_job_commands(path)
    jobs = YAML.safe_load_file(Rails.root.join(path), aliases: true).fetch("jobs")

    jobs.fetch("guards").fetch("steps").map { |step| step["run"].to_s }.join("\n")
  end

  it "requires the guards job beside the aggregate and pull request checks" do
    EXPORTS.each do |path|
      contexts = required_contexts(path)

      expect(contexts).to include("ci-ok", "guards"), path
      expect(contexts.uniq).to eq(contexts), path
    end
  end

  it "runs the workflow policy in the required guards job" do
    %w[.github/workflows/ci.yml template/.github/workflows/ci.yml].each do |path|
      expect(guard_job_commands(path)).to include("script/ci/workflow_policy"), path
    end
  end

  it "ships the same review and payload export" do
    expect(Rails.root.join(".github/rulesets/main.json").read)
      .to eq(Rails.root.join("template/.github/rulesets/main.json").read)
  end
end
