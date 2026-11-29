# frozen_string_literal: true

require "rails_helper"
require "open3"
require "yaml"

RSpec.describe "affected selection in CI" do
  %w[.github/workflows/ci.yml template/.github/workflows/ci.yml].each do |path|
    describe path do
      let(:workflow) { File.read(Rails.root.join(path)) }
      let(:jobs) { YAML.safe_load(workflow, aliases: true).fetch("jobs") }
      let(:affected_select) do
        jobs.fetch("affected").fetch("steps").find do |step|
          step["run"].to_s.include?("script/ci/affected")
        end
      end

      it "consumes the app and engine lanes" do
        expect(workflow).to include("app: ${{ steps.select.outputs.app }}")
        expect(workflow).to include("engines: ${{ steps.select.outputs.engines }}")
        expect(workflow).to include("script/ci/affected --format github")
        expect(workflow).to include("if: needs.affected.outputs.app == 'true'")
        expect(workflow).to include("if: needs.affected.outputs.engines != ''")
        expect(workflow).to include("AFFECTED_ENGINES: ${{ needs.affected.outputs.engines }}")
      end

      it "prepares the test database before either RSpec lane" do
        jobs = YAML.safe_load(workflow, aliases: true).fetch("jobs")
        steps = jobs.fetch("test").fetch("steps")
        names = steps.map { |step| step["name"] }
        prepare = steps.find { |step| step["name"] == "Prepare the test database" }

        expect(prepare).not_to be_nil
        expect(prepare.fetch("if")).to eq(
          "needs.affected.outputs.app == 'true' || needs.affected.outputs.engines != ''"
        )
        expect(prepare.fetch("run")).to include("bin/rails db:prepare")
        expect(prepare.fetch("env")).to include(
          "RAILS_ENV" => "test", "DB_HOST" => "postgres"
        )
        expect(names.index("Prepare the test database")).to be < names.index("Run tests")
        expect(names.index("Prepare the test database")).to be < names.index("Run engine specs")
      end

      it "consumes the design_system narrowing and app e2e projects" do
        expect(workflow).to include("AFFECTED_MODE: ${{ needs.affected.outputs.mode }}")
        expect(workflow).to include("shell: bash")
        expect(workflow).to include("args=(--project design_system)")
        expect(workflow).to include('args=(--project app)')
        expect(workflow).to include('args+=(--project "$name")')
        expect(workflow).to include(
          %q(if find "engines/$name/e2e" -type f -name '*.spec.ts' -print -quit | grep -q .; then)
        )
        expect(workflow).to include('script/ci/e2e "${args[@]}"')
      end

      it "runs the lockfile-only reduced lane and skips the full jobs" do
        expect(workflow).to include("if: needs.affected.outputs.mode == 'lockfile'")
        expect(workflow).to include("bin/bundler-audit")
        expect(workflow).to include("script/ci/npm_audit")
        expect(workflow).to include("script/ci/e2e --project app")
        expect(workflow).to include("if: needs.affected.outputs.mode != 'lockfile'")
      end

      it "leaves page matcher coverage to the full gate" do
        jobs = YAML.safe_load(workflow, aliases: true).fetch("jobs")
        test_steps = jobs.fetch("test").fetch("steps")
        expect(test_steps.map { |step| step["run"].to_s }).not_to include(
          a_string_including("pages:check -- --matchers")
        )
        expect(File.read(Rails.root.join("config/ci.rb"))).to include(
          "npm run pages:check -- --matchers"
        )
      end

      it "rebuilds the production image for either lockfile" do
        %w[Gemfile.lock package-lock.json].each do |path|
          _out, _err, status = Open3.capture3(
            Rails.root.join("script/ci/path_match").to_s,
            "--list", "production_image",
            stdin_data: path
          )
          expect(status).to be_success
        end
      end

      it "keeps the production image and adoption decisions outside the lockfile lane" do
        jobs = YAML.safe_load(workflow, aliases: true).fetch("jobs")
        expect(jobs.fetch("production-image-needed")).not_to have_key("if")
        expect(jobs.dig("production-image", "if")).to eq(
          "needs.production-image-needed.outputs.run == 'true'"
        )

        next unless jobs.key?("adoption-needed")

        expect(jobs.fetch("adoption-needed")).not_to have_key("if")
        expect(jobs.dig("adoption", "if")).to eq("needs.adoption-needed.outputs.current == 'true'")
        expect(jobs.dig("adoption-update", "if")).to eq("needs.adoption-needed.outputs.update == 'true'")
      end

      it "selects every lane on scheduled and manual runs" do
        expect(workflow).to include(
          'if [ "$GITHUB_EVENT_NAME" = "schedule" ] || [ "$GITHUB_EVENT_NAME" = "workflow_dispatch" ]; then'
        )
        expect(workflow).to include("script/ci/affected --all")
        expect(workflow).to include("script/ci/affected --all --format github >> \"$GITHUB_OUTPUT\"")
      end

      # 11_workflow.md: a pull request reads the tested merge commit against its
      # first parent, never the event's base.sha, which a stale branch makes too
      # old; a push reads the whole pushed set from the event's before-SHA, so a
      # multi-commit push is classified from its first commit, not its last.
      it "reads a pull request's change set from the tested merge commit's first parent" do
        expect(affected_select.dig("env", "BASE_SHA")).to eq(
          "${{ github.event_name == 'push' && github.event.before || 'HEAD^1' }}"
        )
        expect(affected_select.fetch("run")).to include('script/ci/affected --base "$BASE_SHA"')
      end

      it "runs every lane when the base commit cannot be read" do
        expect(affected_select.fetch("run")).to include(
          'git rev-parse --verify --quiet "$BASE_SHA^{commit}"'
        )
        expect(affected_select.fetch("run")).to include("script/ci/affected --all")
      end
    end
  end
end
