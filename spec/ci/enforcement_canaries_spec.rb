# frozen_string_literal: true

require "fileutils"
require "open3"
require "rails_helper"
require "tmpdir"

RSpec.describe "enforcement_canaries" do
  root = File.expand_path("../..", __dir__)
  script = File.join(root, "script", "ci", "enforcement_canaries")

  def run_meta(root, script)
    Open3.capture2e(RbConfig.ruby, script, "--root", root)
  end

  # The meta-check reads the real guards and their fixtures. app and engines
  # are copied because canaries under test write engine and app fixtures;
  # only the read-only node_modules tree stays symlinked, so an interrupted
  # spec cannot leave writable fixtures in the repository (#2051).
  def prepare(root, destination)
    %w[config script spec].each do |directory|
      FileUtils.cp_r(File.join(root, directory), destination)
    end
    %w[
      .dependency-cruiser.cjs .prettierignore .prettierrc.json .ruby-version .rubocop.yml
      eslint.config.mjs mise.toml package.json tsconfig.base.json tsconfig.json tsconfig.tooling.json
    ].each do |file|
      FileUtils.cp(File.join(root, file), destination)
    end
    %w[app engines].each do |directory|
      FileUtils.cp_r(File.join(root, directory), File.join(destination, directory))
    end
    FileUtils.ln_s(File.join(root, "node_modules"), File.join(destination, "node_modules"))
  end

  it "passes on the real root and fails closed on broken meta inputs" do
    output, status = run_meta(root, script)
    expect(status.exitstatus).to eq(0), output

    real_engines = Dir.glob(File.join(root, "engines", "**", "*"), File::FNM_DOTMATCH).sort

    Dir.mktmpdir("rafelo-meta-canary-") do |directory|
      prepare(root, directory)
      %w[app engines].each do |writable|
        expect(File.symlink?(File.join(directory, writable))).to be(false), "#{writable} must be copied"
      end
      expect(File.symlink?(File.join(directory, "node_modules"))).to be(true)

      node_modules = File.join(directory, "node_modules")
      FileUtils.rm_f(node_modules)
      FileUtils.mkdir_p(node_modules)
      output, status = run_meta(directory, script)
      expect(status.exitstatus).to eq(1), output
      expect(output).to include("eslint is not installed")

      fake_eslint = File.join(node_modules, ".bin", "eslint")
      FileUtils.mkdir_p(File.dirname(fake_eslint))
      File.write(fake_eslint, "#!/usr/bin/env ruby\nputs '{\"rules\":{}}'\n")
      FileUtils.chmod(0o755, fake_eslint)
      output, status = run_meta(directory, script)
      expect(status.exitstatus).to eq(1), output
      expect(output).to include("exports no rules")

      File.write(fake_eslint, "#!/usr/bin/env ruby\nwarn 'boom'\nexit 1\n")
      output, status = run_meta(directory, script)
      expect(status.exitstatus).to eq(1), output
      expect(output).to include("eslint print-config failed for", "checked 0 (TS-07)")

      FileUtils.rm_rf(node_modules)
      FileUtils.ln_s(File.join(root, "node_modules"), node_modules)

      FileUtils.rm_f(File.join(directory, "config", "ci.rb"))
      output, status = run_meta(directory, script)
      expect(status.exitstatus).to eq(1), output
      expect(output).to include("config/ci.rb is missing")

      File.write(File.join(directory, "config", "ci.rb"),
                 "# step \"Example\", \"script/ci/affected\"\n# step \"Example\", \"script/ci/cops_canary\"\n")
      output, status = run_meta(directory, script)
      expect(status.exitstatus).to eq(1), output
      expect(output).to include("no script/ci steps")

      FileUtils.cp(File.join(root, "config", "ci.rb"), File.join(directory, "config", "ci.rb"))
      File.write(File.join(directory, "script", "ci", "cops", "rafelo", "fake_cop.rb"),
                 "module RuboCop\n  module Cop\n    module Rafelo\n      class FakeCop < Base; end\n    end\n  end\nend\n")
      cops_output, cops_status = Open3.capture2e(RbConfig.ruby,
                                                 File.join(directory, "script", "ci", "cops_canary"),
                                                 chdir: directory)
      expect(cops_status.exitstatus).to eq(1), cops_output
      expect(cops_output).to include("Rafelo/FakeCop")
      FileUtils.rm_f(File.join(directory, "script", "ci", "cops", "rafelo", "fake_cop.rb"))

      config = File.join(directory, ".dependency-cruiser.cjs")
      File.write(config, File.read(config).sub(
        "forbidden: [",
        "forbidden: [\n    {\n      name: \"fake-rule\",\n      severity: \"error\",\n      from: {},\n      to: {}\n    },"
      ))
      output, status = run_meta(directory, script)
      expect(status.exitstatus).to eq(1), output
      expect(output).to include("no canary for fake-rule")
      FileUtils.cp(File.join(root, ".dependency-cruiser.cjs"), config)

      graph = File.join(directory, "script", "ci", "graph_canaries")
      File.write(graph, File.read(graph).sub(/^\s*"pages-render-screens" => .*\n/, ""))
      output, status = run_meta(directory, script)
      expect(status.exitstatus).to eq(1), output
      expect(output).to include("no canary for pages-render-screens")
      FileUtils.cp(File.join(root, "script", "ci", "graph_canaries"), graph)

      ci_config = File.join(directory, "config", "ci.rb")
      File.write(ci_config, File.read(ci_config).sub(
        /^\s*step .*?"script\/ci\/apply_check_canary"\n/, ""
      ))
      output, status = run_meta(directory, script)
      expect(status.exitstatus).to eq(1), output
      expect(output).to include(
        "canary for guard is present but not wired into config/ci.rb: apply_check=apply_check_canary"
      )
      FileUtils.cp(File.join(root, "config", "ci.rb"), ci_config)

      # #2044: a COVERED_BY key whose step disappears is stale coverage; the
      # branch is explicit, carries TS-07, and reports that nothing ran.
      File.write(ci_config, File.read(ci_config).sub(
        /^\s*step .*?"script\/ci\/ratchet_ci"\n/, ""
      ))
      output, status = run_meta(directory, script)
      expect(status.exitstatus).to eq(1), output
      expect(output).to include(
        "coverage names a script not in config/ci.rb: ratchet_ci (TS-07); checked 0"
      )
      FileUtils.cp(File.join(root, "config", "ci.rb"), ci_config)

      eslint_config = File.join(directory, "eslint.config.mjs")
      File.write(eslint_config, File.read(eslint_config).sub(%(      "react/no-danger": "error",\n), ""))
      output, status = run_meta(directory, script)
      expect(status.exitstatus).to eq(1), output
      expect(output).to include("spec ESLint rule is not enabled: react/no-danger")
      FileUtils.cp(File.join(root, "eslint.config.mjs"), eslint_config)

      # #2045: react-hooks/config and react-hooks/gating have config-supplied
      # canary options, so require their base rule entries at real paths too;
      # disabling them in the repository config must fail the meta-check.
      File.write(eslint_config, File.read(eslint_config).sub(
        "      ...reactHooks.configs.recommended.rules,\n",
        "      ...reactHooks.configs.recommended.rules,\n" \
        "      \"react-hooks/config\": \"off\",\n" \
        "      \"react-hooks/gating\": \"off\",\n"
      ))
      output, status = run_meta(directory, script)
      expect(status.exitstatus).to eq(1), output
      expect(output).to include("spec ESLint rule is not enabled:", "react-hooks/config", "react-hooks/gating")
      FileUtils.cp(File.join(root, "eslint.config.mjs"), eslint_config)

      # #2045: the case table must cover every spec-named third-party rule
      # (react/jsx-no-literals, FE-11, and the react-hooks recommended rules,
      # FE-10). Removing their cases fails the meta-check instead of silently
      # dropping their proofs. Run the copied meta script so it reads the
      # copied table.
      meta_copy = File.join(directory, "script", "ci", "enforcement_canaries")
      cases = File.join(directory, "script", "ci", "eslint", "canary_cases.rb")
      File.write(
        cases,
        File.read(cases)
            .gsub('"react/jsx-no-literals"', '"react/no-danger"')
            .gsub('"react-hooks/rules-of-hooks"', '"react-hooks/purity"')
      )
      output, status = run_meta(directory, meta_copy)
      expect(status.exitstatus).to eq(1), output
      expect(output).to include("no canary for", "react/jsx-no-literals", "react-hooks/rules-of-hooks")
      FileUtils.cp(File.join(root, "script", "ci", "eslint", "canary_cases.rb"), cases)

      plugin = File.join(directory, "script", "ci", "eslint", "rafelo.mjs")
      File.write(plugin, File.read(plugin).sub(
        "rules: {",
        'rules: { "fake-rule": skipNeedsIssue,'
      ))
      File.write(eslint_config, File.read(eslint_config).sub(
        %("rafelo/skip-needs-issue": "error",),
        %("rafelo/skip-needs-issue": "error",\n      "rafelo/fake-rule": "error",)
      ))
      output, status = run_meta(directory, script)
      expect(status.exitstatus).to eq(1), output
      expect(output).to include("no canary for rafelo/fake-rule")

      # #1580: a new wired guard without a canary fails the meta-check; adding
      # its canary and wiring it satisfies the requirement.
      FileUtils.cp(File.join(root, "eslint.config.mjs"), eslint_config)
      FileUtils.cp(File.join(root, "script", "ci", "eslint", "rafelo.mjs"), plugin)
      guard = File.join(directory, "script", "ci", "audit_guard")
      File.write(guard, "#!/usr/bin/env ruby\n")
      File.write(ci_config, File.read(ci_config).sub(
        /^end\n/, "  step \"Audit: guard\", \"script/ci/audit_guard\"\nend\n"
      ))
      output, status = run_meta(directory, script)
      expect(status.exitstatus).to eq(1), output
      expect(output).to include("no canary for guard audit_guard")

      File.write(File.join(directory, "script", "ci", "audit_guard_canary"), "#!/usr/bin/env ruby\n")
      File.write(ci_config, File.read(ci_config).sub(
        "  step \"Audit: guard\", \"script/ci/audit_guard\"\n",
        "  step \"Audit: guard\", \"script/ci/audit_guard\"\n" \
        "  step \"Audit: guard canary\", \"script/ci/audit_guard_canary\"\n"
      ))
      output, status = run_meta(directory, script)
      expect(status.exitstatus).to eq(0), output

      # #2043: the plural `_canaries` spelling is found by the same list the
      # wiring check reads, so a plural canary cannot sit outside it.
      FileUtils.mv(File.join(directory, "script", "ci", "audit_guard_canary"),
                   File.join(directory, "script", "ci", "audit_guard_canaries"))
      File.write(File.join(directory, "script", "ci", "audit_guard_canaries"),
                 "#!/usr/bin/env ruby\nputs \"audit_guard\" if ARGV.include?(\"--covered\")\n")
      File.write(ci_config, File.read(ci_config).sub(
        "  step \"Audit: guard canary\", \"script/ci/audit_guard_canary\"\n", ""
      ))
      meta = File.join(directory, "script", "ci", "enforcement_canaries")
      File.write(meta, File.read(meta).sub(
        %(  "ratchet_ci" => "ratchet_canary",\n),
        %(  "ratchet_ci" => "ratchet_canary",\n  "audit_guard" => "audit_guard_canaries",\n)
      ))
      output, status = run_meta(directory, meta)
      expect(status.exitstatus).to eq(1), output
      expect(output).to include(
        "canary for guard is present but not wired into config/ci.rb: audit_guard=audit_guard_canaries"
      )

      File.write(ci_config, File.read(ci_config).sub(
        "  step \"Audit: guard\", \"script/ci/audit_guard\"\n",
        "  step \"Audit: guard\", \"script/ci/audit_guard\"\n" \
        "  step \"Audit: guard canary\", \"script/ci/audit_guard_canaries\"\n"
      ))
      output, status = run_meta(directory, meta)
      expect(status.exitstatus).to eq(0), output

      # #2049: a claim must match what the canary exercises. This script's
      # table claims actions_pinned/page_props/pins; another canary prints its
      # own list with --covered, so a wrong map entry fails.
      File.write(meta, File.read(meta).sub(
        %(  "ratchet_ci" => "ratchet_canary",\n),
        %(  "ratchet_ci" => "release_canary",\n)
      ))
      output, status = run_meta(directory, meta)
      expect(status.exitstatus).to eq(1), output
      expect(output).to include(
        "canary claim does not name the covered guard: ratchet_ci (claimed by release_canary)"
      )

      # #2051: the writable engine fixtures stayed in the temp root.
      after_engines = Dir.glob(File.join(root, "engines", "**", "*"), File::FNM_DOTMATCH).sort
      expect(after_engines).to eq(real_engines),
                               "added: #{(after_engines - real_engines).inspect}; " \
                               "removed: #{(real_engines - after_engines).inspect}"
    end

    Dir.mktmpdir("rafelo-meta-empty-") do |directory|
      output, status = run_meta(directory, script)
      expect(status.exitstatus).to eq(1), output
      expect(output).to include("config/ci.rb is missing; checked 0")
    end
  end
end
