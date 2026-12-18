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

      it "gives examples-removable the 40-minute bound the gate has" do
        expect(jobs.dig("examples-removable", "timeout-minutes")).to eq(40)
        expect(jobs.dig("gate", "timeout-minutes")).to eq(40)
      end

      it "runs the lockfile-only reduced lane and skips the full jobs" do
        expect(workflow).to include("if: needs.affected.outputs.mode == 'lockfile'")
        expect(workflow).to include("bin/bundler-audit")
        expect(workflow).to include("script/ci/npm_audit")
        expect(workflow).to include("script/ci/e2e --project app")
        expect(workflow).to include("if: needs.affected.outputs.mode != 'lockfile'")
      end

      it "leaves page matcher coverage to the full gate" do
        test_steps = jobs.fetch("test").fetch("steps")
        expect(test_steps.map { |step| step["run"].to_s }).not_to include(
          a_string_including("pages:check")
        )
        expect(File.read(Rails.root.join("config/ci.rb"))).to include(
          "npm run pages:check -- --matchers"
        )
      end

      it "pulls every postgres service image through mirror.gcr.io by digest" do
        images = jobs.values.filter_map { |job| job.dig("services", "postgres", "image") }

        expect(images).not_to be_empty
        images.each do |image|
          expect(image).to match(%r{\Amirror\.gcr\.io/library/postgres:\d+\.\d+@sha256:[0-9a-f]{64}\z})
        end
      end

      # FE-21: the gate restores every module's RSpec suite on every
      # non-lockfile run once the pull request is ready, but the narrowed e2e
      # lane is not restored, so module Playwright suites stay unrun until the
      # API file changes. 05, 09 and 12_hardening state exactly that (the old
      # claim, "the gate runs Playwright too", was false).
      it "documents that the gate restores RSpec but not the narrowed e2e lane" do
        ready = "github.event_name != 'pull_request' || github.event.pull_request.draft == false"
        gate = jobs.fetch("gate")
        expect(gate.fetch("steps").map { |step| step["run"].to_s }).to include("bin/ci")
        expect(gate.fetch("if")).to eq("needs.affected.outputs.mode != 'lockfile' && (#{ready})")
        expect(jobs.dig("examples-removable", "if")).to eq(
          "needs.affected.outputs.mode != 'lockfile' && (#{ready})"
        )
        ci_ok = jobs.fetch("ci-ok").fetch("steps").map { |step| step["run"].to_s }.join("\n")
        expect(ci_ok).to include("script/ci/ci_ok")

        ci = File.read(Rails.root.join("config/ci.rb"))
        expect(ci).to include('step "Tests: RSpec"')
        expect(ci).to include('step "Tests: engine specs"')
        expect(ci).not_to include("script/ci/e2e")

        e2e = jobs.fetch("e2e").fetch("steps").map { |step| step["run"].to_s }.join("\n")
        expect(e2e).to include("--project design_system")
        expect(e2e).to include('[ "$AFFECTED_APP" = "true" ] && [ -z "$AFFECTED_ENGINES" ]; then')
        expect(e2e).to include("args=(--project app)")
        expect(Rails.root.join("engines/design_system/e2e/catalog.spec.ts")).to exist

        frontend_tests = jobs.fetch("test").fetch("steps").find do |step|
          step["name"] == "Run frontend tests"
        end
        expect(frontend_tests.fetch("run")).to eq("npm test")
        expect(frontend_tests).not_to have_key("if")

        frontend = File.read(Rails.root.join("docs/architecture/05_frontend.md"))
        fe21 = frontend[/^### FE-21.*?(?=^## |\z)/m]
        expect(fe21.gsub(/\s+/, " ")).to include("module Playwright suites stay unrun")
        expect(fe21.gsub(/\s+/, " ")).to include("its visual regression suite included")
        expect(fe21.gsub(/\s+/, " ")).to include(
          "a non-narrow run selects the module (the API file changes, the module does, " \
          "or a global input does)"
        )
        expect(fe21.gsub(/\s+/, " ")).not_to match(/selects the module \([^)]*\bthe app\b/)
        expect(fe21.gsub(/\s+/, " ")).not_to include("Playwright suites included")

        enforcement = File.read(Rails.root.join("docs/architecture/09_enforcement.md"))
        row = enforcement.lines.find { |line| line.start_with?("| FE-21 |") }
        narrowing = enforcement[/^- `engines\/design_system` is a global input\..*?(?=^- )/m].to_s
        expect(row).to include("module Playwright is unrun")
        expect(row.gsub(/\s+/, " ")).not_to include("Playwright suites included")
        expect(narrowing.gsub(/\s+/, " ")).to include("module Playwright suites are unrun")
        expect(narrowing.gsub(/\s+/, " ")).to include("removes duplicate RSpec work")
        expect(narrowing.gsub(/\s+/, " ")).not_to include("Playwright projects")

        hardening = File.read(Rails.root.join("docs/architecture/12_hardening.md"))
        gap = hardening.lines.find { |line| line.start_with?("| 90 |") }
        expect(gap).to include("leaves module Playwright suites unrun")
        expect(gap.gsub(/\s+/, " ")).not_to include("gate runs Playwright")
        expect(gap.gsub(/\s+/, " ")).not_to match(/\bthe app\b/)

        traceability = File.read(Rails.root.join("docs/development/traceability.md"))
        trace_row = traceability.lines.find { |line| line.start_with?("| FE-21 ") }
        expect(trace_row).to include("module Playwright is unrun")
        expect(trace_row.gsub(/\s+/, " ")).not_to include("gate runs Playwright")
        expect(trace_row.gsub(/\s+/, " ")).not_to match(/\bthe app\b/)
      end

      it "rebuilds the production image for either lockfile" do
        %w[Gemfile.lock package-lock.json].each do |path|
          _out, _err, status = Open3.capture3(
            Rails.root.join("script/ci/path_match").to_s,
            "--list", "production_image_skip", "--all", "--null",
            stdin_data: "#{path}\0"
          )
          expect(status).not_to be_success
        end
      end

      it "keeps the production image and adoption decisions outside the lockfile lane" do
        jobs = YAML.safe_load(workflow, aliases: true).fetch("jobs")
        expect(jobs.fetch("production-image-needed")).not_to have_key("if")
        expect(jobs.dig("production-image", "if")).to eq(
          "needs.production-image-needed.outputs.run == 'true'"
        )

        next unless jobs.key?("adoption-needed")

        ready = "github.event_name != 'pull_request' || github.event.pull_request.draft == false"
        expect(jobs.fetch("adoption-needed")).not_to have_key("if")
        expect(jobs.dig("adoption", "if")).to eq(
          "needs.adoption-needed.outputs.current == 'true' && (#{ready})"
        )
        expect(jobs.dig("adoption-update", "if")).to eq(
          "needs.adoption-needed.outputs.update == 'true' && (#{ready})"
        )
      end

      it "selects every lane on scheduled and manual runs" do
        run = affected_select.fetch("run")
        expect(run).to include(
          'if [ "$GITHUB_EVENT_NAME" = "schedule" ] || [ "$GITHUB_EVENT_NAME" = "workflow_dispatch" ]; then'
        )
        expect(run).to include("script/ci/affected --all")
        expect(run).to include("script/ci/affected --all --format github >> \"$GITHUB_OUTPUT\"")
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

      # The scheduled branch also contains "--all", so searching the whole
      # block cannot tell the fallback apart. Read the else branch alone.
      def fallback_commands(run = affected_select.fetch("run"))
        lines = run.lines.map(&:strip).reject do |line|
          line.empty? || line.start_with?("#")
        end
        else_index = lines.index("else")
        expect(else_index).not_to be_nil
        lines.drop(else_index + 1).take_while { |line| line != "fi" }
      end

      it "runs every lane when the base commit cannot be read" do
        expect(affected_select.fetch("run")).to include(
          'git rev-parse --verify --quiet "$BASE_SHA^{commit}"'
        )
        expect(fallback_commands).to eq(
          [
            "script/ci/affected --all",
            %(script/ci/affected --all --format github >> "$GITHUB_OUTPUT")
          ]
        )
        expect(fallback_commands.join("\n")).not_to include("--base")
      end

      # A changed fallback must fail the pin above. The mutation rewrites only
      # the else branch, which a whole-block "--all" search would not notice.
      it "fails when the fallback selects from a base commit" do
        run = affected_select.fetch("run")
        mutated = run.sub(
          /else\n(?:\s*#[^\n]*\n)*\s*script\/ci\/affected --all\n/,
          "else\nscript/ci/affected --base \"$BASE_SHA\"\n"
        )

        expect(mutated).not_to eq(run)
        expect(fallback_commands(mutated)).not_to eq(
          [
            "script/ci/affected --all",
            %(script/ci/affected --all --format github >> "$GITHUB_OUTPUT")
          ]
        )
        expect(fallback_commands(mutated)).to include(
          'script/ci/affected --base "$BASE_SHA"'
        )
      end

      # #1339: adopters copy the excerpt, so it must document the shipped
      # step (WF-03, WF-05), not the superseded --base HEAD^1 reading.
      it "keeps the documented ci.yml excerpt in step with the workflow" do
        doc = File.read(Rails.root.join("docs/architecture/11_workflow.md"))
        excerpt = doc[/```yaml\n# \.github\/workflows\/ci\.yml \(excerpt\)\n(.*?)```/m, 1]
        expect(excerpt).not_to be_nil
        documented_step = YAML.safe_load(excerpt)
          .fetch("jobs").fetch("affected").fetch("steps")
          .find { |step| step["run"].to_s.include?("script/ci/affected") }

        expect(documented_step).not_to be_nil
        expect(documented_step.fetch("run")).to eq(affected_select.fetch("run"))
        expect(documented_step.fetch("env")).to eq(affected_select.fetch("env"))
      end
    end
  end
end
