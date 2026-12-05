# frozen_string_literal: true

require "rails_helper"
require "open3"
require "yaml"

# The generator-smoke decision runs the same path matcher as the production
# image decision. A hand-written `grep -Eq` under `pipefail` can lose a large
# change set to SIGPIPE, and the spec must pin the output wiring (WF-05,
# TS-07).
RSpec.describe "Generator smoke workflow" do
  %w[.github/workflows/ci.yml template/.github/workflows/ci.yml].each do |path|
    describe path do
      let(:jobs) { YAML.safe_load_file(Rails.root.join(path), aliases: true).fetch("jobs") }
      let(:job) { jobs.fetch("generator-smoke") }

      def matched?(path)
        _out, _err, status = Open3.capture3(
          Rails.root.join("script/ci/path_match").to_s,
          "--list", "generator_smoke", "--null",
          stdin_data: "#{path}\0"
        )
        status.success?
      end

      it "matches the generator and registry paths and nothing else" do
        %w[
          engines/core/lib/generators/rafelo/module/module_generator.rb
          engines/core/app/models/rafelo/core/modules.rb
          engines/core/app/models/rafelo/core/page_props.rb
          engines/core/app/frontend/contracts/page.ts
          config/routes.rb
          engines/example_orders/config/routes.rb
          script/ci/generator_smoke
          engines/core/lib/generators/สวัสดี.rb
        ].each do |input|
          expect(matched?(input)).to be(true)
        end

        %w[
          docs/readme.md
          app/models/user.rb
          engines/core/spec/requests/gateway_spec.rb
          spec/template/generator_smoke_workflow_spec.rb
        ].each do |input|
          expect(matched?(input)).to be(false)
        end
      end

      it "drains a change set larger than the pipe buffer before matching" do
        paths = [ "config/routes.rb" ] + 5_000.times.map { |index| "docs/generated/#{index}.md" }
        input = paths.join("\0")

        _out, _err, status = Open3.capture3(
          Rails.root.join("script/ci/path_match").to_s,
          "--list", "generator_smoke", "--null",
          stdin_data: input
        )

        expect(input.bytesize).to be > 64 * 1024
        expect(status).to be_success
      end

      it "wires the decision output to the generator smoke job" do
        needed = jobs.fetch("smoke-needed")
        decide = needed.fetch("steps").find { |candidate| candidate["id"] == "decide" }

        expect(needed.dig("outputs", "run")).to eq("${{ steps.decide.outputs.run }}")
        expect(decide.dig("env", "EVENT_NAME")).to eq("${{ github.event_name }}")
        expect(decide.dig("env", "BASE_SHA"))
          .to eq("${{ github.event_name == 'push' && github.event.before || 'HEAD^1' }}")
        expect(decide.fetch("run")).to include(
          '[ "$EVENT_NAME" = "schedule" ] || [ "$EVENT_NAME" = "workflow_dispatch" ]'
        )
        expect(decide.fetch("run")).to include(
          "script/ci/path_match --list generator_smoke --null --paths"
        )
        expect(decide.fetch("run")).to include("git diff --name-only -z")
        expect(decide.fetch("run")).to include("matcher_status")
        expect(decide.fetch("run")).to include('[ "$matcher_status" -ne 1 ]')
        expect(decide.fetch("run")).to include("run: path matcher error")
        expect(decide.fetch("run")).not_to include("grep -Eq")
        expect(job.fetch("needs")).to include("smoke-needed")
        expect(job.fetch("if")).to include("needs.smoke-needed.outputs.run == 'true'")
        expect(job.fetch("if")).to include("needs.affected.outputs.mode != 'lockfile'")
      end
    end
  end
end
