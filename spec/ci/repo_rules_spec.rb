# frozen_string_literal: true

require "rails_helper"
load Rails.root.join("script/ci/repo_rules").to_s

RSpec.describe RepoRules do
  describe RepoRules::ActiveRuleset do
    it "selects the tag ruleset whose name matches the committed export" do
      rulesets = [
        { "id" => 1, "name" => "other release tags", "target" => "tag", "enforcement" => "active" },
        { "id" => 2, "name" => "release-tags", "target" => "tag", "enforcement" => "active" }
      ]

      selected = described_class.select_tag_ruleset(rulesets, expected_name: "release tags")

      expect(selected["id"]).to eq(2)
    end

    it "falls back to the first active tag ruleset when no name matches" do
      rulesets = [
        { "id" => 1, "name" => "other release tags", "target" => "tag", "enforcement" => "active" },
        { "id" => 2, "name" => "release-tags", "target" => "tag", "enforcement" => "active" }
      ]

      selected = described_class.select_tag_ruleset(rulesets, expected_name: "unknown")

      expect(selected["id"]).to eq(1)
    end

    it "ignores inactive tag rulesets" do
      rulesets = [
        { "id" => 1, "name" => "release tags", "target" => "tag", "enforcement" => "evaluate" },
        { "id" => 2, "name" => "release-tags", "target" => "tag", "enforcement" => "active" }
      ]

      selected = described_class.select_tag_ruleset(rulesets, expected_name: "release tags")

      expect(selected["id"]).to eq(2)
    end
  end

  describe RepoRules::Comparer do
    it "reports a tag ruleset whose scope differs from the export" do
      expected = {
        "target" => "tag",
        "conditions" => { "ref_name" => { "include" => [ "refs/tags/v*" ], "exclude" => [] } },
        "rules" => []
      }
      active = {
        "conditions" => { "ref_name" => { "include" => [ "refs/tags/*" ], "exclude" => [] } },
        "rules" => []
      }

      findings = described_class.new(expected: expected, root: Dir.mktmpdir).findings(active)

      expect(findings).to include(include("the active tag ruleset conditions are"))
    end
  end
end
