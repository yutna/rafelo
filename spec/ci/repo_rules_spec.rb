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

    it "selects the active branch ruleset whose name matches the export" do
      rulesets = [
        { "id" => 1, "name" => "other", "target" => "branch", "enforcement" => "active" },
        { "id" => 2, "name" => "main", "target" => "branch", "enforcement" => "active" },
        { "id" => 3, "name" => "main", "target" => "tag", "enforcement" => "active" }
      ]

      selected = described_class.select_branch_ruleset(rulesets, expected_name: "main")

      expect(selected["id"]).to eq(2)
    end
  end

  describe RepoRules::Comparer do
    def comparer(expected)
      RepoRules::Comparer.new(expected: expected, root: Dir.mktmpdir)
    end

    it "reports a tag ruleset whose scope differs from the export" do
      expected = {
        "target" => "tag",
        "enforcement" => "active",
        "bypass_actors" => [],
        "conditions" => { "ref_name" => { "include" => [ "refs/tags/v*" ], "exclude" => [] } },
        "rules" => []
      }
      active = {
        "enforcement" => "active",
        "bypass_actors" => [],
        "conditions" => { "ref_name" => { "include" => [ "refs/tags/*" ], "exclude" => [] } },
        "rules" => []
      }

      findings = comparer(expected).findings(active)

      expect(findings).to include(include("the active tag ruleset conditions are"))
    end

    it "reports a branch ruleset whose scope no longer includes the default branch" do
      expected = {
        "target" => "branch",
        "enforcement" => "active",
        "bypass_actors" => [],
        "conditions" => { "ref_name" => { "include" => [ "~DEFAULT_BRANCH" ], "exclude" => [] } },
        "rules" => []
      }
      active = {
        "enforcement" => "active",
        "bypass_actors" => [],
        "conditions" => { "ref_name" => { "include" => [ "refs/heads/other" ], "exclude" => [] } },
        "rules" => []
      }

      findings = comparer(expected).findings(active)

      expect(findings).to include(include("the active ruleset conditions are"))
    end

    it "records the unreadable bypass list as a limit with the read-only workflow token" do
      expected = { "target" => "branch", "enforcement" => "active", "bypass_actors" => [],
                   "rules" => [ { "type" => "deletion" } ] }
      active = { "enforcement" => "active", "rules" => [ { "type" => "deletion" } ] }
      comparer = RepoRules::Comparer.new(expected: expected, root: Dir.mktmpdir, bypass_limit: true)

      expect(comparer.findings(active)).to eq([])
      expect(comparer.notices).to include(a_string_including("recorded limit"))
    end

    it "compares bypass actors order-insensitively" do
      alice = { "actor_type" => "User", "actor_id" => 1, "bypass_mode" => "always" }
      team = { "actor_type" => "Team", "actor_id" => 2, "bypass_mode" => "pull_request" }
      expected = { "target" => "branch", "enforcement" => "active", "bypass_actors" => [ alice, team ],
                   "rules" => [ { "type" => "deletion" } ] }
      active = { "enforcement" => "active", "bypass_actors" => [ team, alice ],
                 "rules" => [ { "type" => "deletion" } ] }

      expect(comparer(expected).findings(active)).to eq([])
    end

    it "reports bypass actor and enforcement drift" do
      expected = { "target" => "branch", "enforcement" => "active", "bypass_actors" => [],
                   "rules" => [ { "type" => "deletion" } ] }
      active = {
        "enforcement" => "evaluate",
        "bypass_actors" => [
          { "actor_type" => "RepositoryRole", "actor_id" => 5, "bypass_mode" => "always" }
        ],
        "rules" => [ { "type" => "deletion" } ]
      }

      findings = comparer(expected).findings(active)

      expect(findings).to include(include("bypass_actors"), include("enforcement is"))
    end

    it "fails closed when a payload has no bypass_actors field" do
      expected = { "target" => "branch", "enforcement" => "active", "bypass_actors" => [],
                   "rules" => [ { "type" => "deletion" } ] }
      active = { "enforcement" => "active", "rules" => [ { "type" => "deletion" } ] }

      findings = comparer(expected).findings(active)

      expect(findings).to include(a_string_including("cannot read bypass actors with this token"))
    end
  end
end
