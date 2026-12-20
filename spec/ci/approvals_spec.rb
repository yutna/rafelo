# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("script/ci/approvals").to_s

RSpec.describe Approvals do
  def review(login, state)
    { "user" => { "login" => login }, "state" => state }
  end

  it "strips an inline comment from the owner list" do
    entries = described_class.parse_codeowners("*.js @js-owner #This is an inline comment.\n")

    expect(entries.first.pattern).to eq("*.js")
    expect(entries.first.owners).to eq([ "js-owner" ])
  end

  it "matches a directory pattern's contents but not a sibling file" do
    entry = described_class.parse_codeowners("docs/*/ @owner\n").first

    expect(entry.match?("docs/README.md")).to be(false)
    expect(entry.match?("docs/build-app/troubleshooting.md")).to be(true)
  end

  def codeowners(text)
    described_class::Codeowners.new(described_class.parse_codeowners(text))
  end

  it "gives the last matching pattern precedence" do
    owners = codeowners("* @maintainer\n/script/ci/ @security\n")

    expect(owners.owners_for("script/ci/guard")).to eq([ "security" ])
    expect(owners.owners_for("README.md")).to eq([ "maintainer" ])
  end

  it "uses only the last of two identical patterns" do
    owners = codeowners("*.js @alice\n*.js @bob\n")

    expect(owners.owners_for("app.js")).to eq([ "bob" ])
  end

  it "treats an ownerless last match as unowned" do
    owners = codeowners("/apps/ @octocat\n/apps/github\n")

    expect(owners.owners_for("apps/github/x.rb")).to eq([])
    expect(owners.guard_entry?("apps/github/x.rb")).to be(false)
    expect(owners.owners_for("apps/shop/x.rb")).to eq([ "octocat" ])
  end

  it "separates user logins from teams and emails" do
    owners = codeowners("/script/ci/ @owner @example-org/team docs@example.com\n")

    expect(owners.user_owner_logins).to eq([ "owner" ])
    expect(owners.unsupported_owners).to contain_exactly("example-org/team", "docs@example.com")
  end

  it "recognizes the template placeholder as a non-approvable owner" do
    expect(described_class.placeholder_owner?("OWNER")).to be(true)
    expect(described_class.placeholder_owner?("alice")).to be(false)
  end

  it "excludes the template placeholder from approvable user owners" do
    owners = codeowners("/script/ci/ @OWNER @alice\n")

    expect(owners.user_owner_logins).to eq([ "alice" ])
    expect(described_class.approvable_owner?("OWNER")).to be(false)
    expect(described_class.approvable_owner?("alice")).to be(true)
    expect(
      described_class.approved_by_owner?([ "OWNER" ], [ review("OWNER", "APPROVED") ], author: "outsider")
    ).to be(false)
    expect(
      described_class.approved_by_owner?(
        [ "OWNER", "alice" ], [ review("alice", "APPROVED") ], author: "outsider"
      )
    ).to be(true)
  end

  it "guards the SEC-16 tool, its canaries and its fixtures in both CODEOWNERS files" do
    paths = %w[
      lib/tasks/formats.rake
      spec/tasks/formats_spec.rb
      spec/config/formats_spec.rb
      spec/support/persisted_formats_reader.rb
      spec/fixtures/formats/v0.70.0/jobs.json
    ]

    %w[.github/CODEOWNERS template/.github/CODEOWNERS].each do |file|
      codeowners = described_class::Codeowners.new(
        described_class.parse_codeowners(Rails.root.join(file).read)
      )
      paths.each do |path|
        expect(codeowners.guard_entry?(path)).to be(true), "#{file} does not guard #{path}"
      end
    end
  end

  it "guards every row of the 09 guard table in both CODEOWNERS files" do
    guarded = %w[
      eslint.config.mjs
      .dependency-cruiser.cjs
      packwerk.yml
      .rubocop.yml
      script/ci/cops/example_cop.rb
      script/ci/eslint/rafelo.mjs
      package.yml
      engines/billing/package.yml
      config/budgets.yml
      engines/billing/config/budgets.yml
      config/ci_time.yml
      config/check_cache.yml
      spec/enforcement/example_spec.rb
      lib/tasks/formats.rake
      spec/tasks/formats_spec.rb
      spec/config/formats_spec.rb
      spec/support/persisted_formats_reader.rb
      spec/fixtures/formats/v0.70.0/jobs.json
      config/production_routes.yml
      script/ci/guard_approval
      config/ci.rb
      .github/CODEOWNERS
      .github/workflows/ci.yml
      .github/rulesets/main.json
      .github/actions/setup/action.yml
      .github/dependabot.yml
      .github/ISSUE_TEMPLATE/implementation.yml
    ]
    unowned = %w[config/ratchets.yml engines/billing/config/ratchets.yml]

    %w[.github/CODEOWNERS template/.github/CODEOWNERS].each do |file|
      codeowners = described_class::Codeowners.new(
        described_class.parse_codeowners(Rails.root.join(file).read)
      )
      guarded.each do |path|
        expect(codeowners.guard_entry?(path)).to be(true), "#{file} does not guard #{path}"
      end
      unowned.each do |path|
        expect(codeowners.guard_entry?(path)).to be(false), "#{file} guards #{path}"
      end
    end
  end

  it "guards this repository's template source, meta-canary and parity spec" do
    root = described_class::Codeowners.new(
      described_class.parse_codeowners(Rails.root.join(".github/CODEOWNERS").read)
    )
    %w[
      template/.github/CODEOWNERS
      template/adopter/spec/fixtures/formats/v0.1.0/jobs.json
      spec/ci/approvals_spec.rb
      spec/template/kernel_update_spec.rb
    ].each do |path|
      expect(root.guard_entry?(path)).to be(true), ".github/CODEOWNERS does not guard #{path}"
    end
  end

  it "matches a changed path whose bytes are not valid UTF-8" do
    entry = described_class.parse_codeowners("* @owner\n").first

    expect(entry.match?("script/ci/\xFF.rb".b)).to be(true)
  end

  it "counts only approvals submitted against the current head" do
    reviews = [
      review("owner", "APPROVED").merge("commit_id" => "old"),
      review("alice", "APPROVED").merge("commit_id" => "current")
    ]

    expect(described_class.approved_logins(reviews, author: "author", head_sha: "current")).to eq([ "alice" ])
    expect(
      described_class.approved_by_owner?([ "owner" ], reviews, author: "author", head_sha: "current")
    ).to be(false)
  end

  it "keeps an old-head change request blocking every approval" do
    reviews = [
      review("owner", "CHANGES_REQUESTED").merge("commit_id" => "old"),
      review("alice", "APPROVED").merge("commit_id" => "current")
    ]

    expect(described_class.approved_logins(reviews, author: "author", head_sha: "current")).to eq([])
    expect(
      described_class.approved_by_owner?([ "alice" ], reviews, author: "author", head_sha: "current")
    ).to be(false)
  end

  it "lets a later current-head approval replace the same reviewer's old-head change request" do
    reviews = [
      review("owner", "CHANGES_REQUESTED").merge("commit_id" => "old"),
      review("owner", "APPROVED").merge("commit_id" => "current")
    ]

    expect(described_class.approved_logins(reviews, author: "author", head_sha: "current")).to eq([ "owner" ])
  end

  it "reads every review page from the public API fallback" do
    allow(Open3).to receive(:capture2).and_raise(Errno::ENOENT)
    first = "https://api.github.com/repos/acme/app/pulls/7/reviews?per_page=100&page=1"
    second = "https://api.github.com/repos/acme/app/pulls/7/reviews?per_page=100&page=2"
    stub_request(:get, first)
      .to_return(status: 200, body: JSON.generate([ review("owner", "APPROVED") ]),
                 headers: { "Content-Type" => "application/json", "Link" => "<#{second}>; rel=\"next\"" })
    stub_request(:get, second)
      .to_return(status: 200, body: JSON.generate([ review("owner", "CHANGES_REQUESTED") ]),
                 headers: { "Content-Type" => "application/json" })

    reviews = described_class.reviews(pr: 7, repository: "acme/app")

    expect(reviews.map { |entry| entry["state"] }).to eq(%w[APPROVED CHANGES_REQUESTED])
  end
end
