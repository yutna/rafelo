# frozen_string_literal: true

require "fileutils"
require "open3"
require "rails_helper"
require "tmpdir"

# TS-07: a canary runs at real paths, so a renamed path must fail it instead of
# leaving a green canary against a stale virtual path.
RSpec.describe "eslint_canary paths" do
  root = File.expand_path("../..", __dir__)
  cases = File.join(root, "script", "ci", "eslint", "canary_cases")

  it "fails with checked 0 when a path does not exist" do
    Dir.mktmpdir("rafelo-eslint-paths-") do |directory|
      output, status = Open3.capture2e(
        RbConfig.ruby, "-r", cases, "-e",
        "Rafelo::ESLintCanary.existing_path(ARGV[0], 'engines/core/app/frontend/missing.ts')",
        directory
      )

      expect(status.exitstatus).to eq(1), output
      expect(output).to include("none of engines/core/app/frontend/missing.ts is a file; checked 0")
    end
  end

  it "refuses a directory as a path" do
    Dir.mktmpdir("rafelo-eslint-paths-") do |directory|
      FileUtils.mkdir_p(File.join(directory, "engines/core/app/frontend/folder.tsx"))

      output, status = Open3.capture2e(
        RbConfig.ruby, "-r", cases, "-e",
        "Rafelo::ESLintCanary.existing_path(ARGV[0], 'engines/core/app/frontend/folder.tsx')",
        directory
      )

      expect(status.exitstatus).to eq(1), output
      expect(output).to include("none of engines/core/app/frontend/folder.tsx is a file; checked 0")
    end
  end

  it "keeps the examples-removable fallback" do
    Dir.mktmpdir("rafelo-eslint-fallback-") do |directory|
      FileUtils.mkdir_p(File.join(directory, "app", "frontend", "pages", "home"))
      File.write(File.join(directory, "app", "frontend", "pages", "home", "index.tsx"), "")

      output, status = Open3.capture2e(
        RbConfig.ruby, "-r", cases, "-e",
        "puts Rafelo::ESLintCanary.existing_path(ARGV[0], " \
        "'engines/example_orders/app/frontend/pages/orders/index.tsx', " \
        "'app/frontend/pages/home/index.tsx')",
        directory
      )

      expect(status.exitstatus).to eq(0), output
      expect(output).to include("app/frontend/pages/home/index.tsx")
    end
  end
end

# #1163: one reader for both canaries; a failed or non-JSON answer aborts with
# the rule ID and a count of 0 instead of leaking a JSON::ParserError.
RSpec.describe "eslint print-config reader" do
  support = File.expand_path("../../script/ci/eslint/support", __dir__)

  def run_reader(support, root)
    Open3.capture2e(
      RbConfig.ruby, "-r", support, "-e",
      "Rafelo::ESLint.print_config(ARGV[0], 'app/frontend/x.ts')", root
    )
  end

  def fake_eslint(root, body)
    binary = File.join(root, "node_modules", ".bin", "eslint")
    FileUtils.mkdir_p(File.dirname(binary))
    File.write(binary, "#!/usr/bin/env ruby\n#{body}\n")
    FileUtils.chmod(0o755, binary)
  end

  it "fails with the rule ID and checked 0 on invalid JSON" do
    Dir.mktmpdir("rafelo-eslint-reader-") do |root|
      fake_eslint(root, "puts 'not json'")
      output, status = run_reader(support, root)

      expect(status.exitstatus).to eq(1), output
      expect(output).to include("invalid JSON for app/frontend/x.ts; checked 0 (TS-07)")
    end
  end

  it "fails with the rule ID and checked 0 when the binary fails" do
    Dir.mktmpdir("rafelo-eslint-reader-") do |root|
      fake_eslint(root, "warn 'boom'; exit 2")
      output, status = run_reader(support, root)

      expect(status.exitstatus).to eq(1), output
      expect(output).to include("failed for app/frontend/x.ts: boom; checked 0 (TS-07)")
    end
  end

  it "fails with the rule ID and checked 0 on non-object JSON" do
    Dir.mktmpdir("rafelo-eslint-reader-") do |root|
      fake_eslint(root, "puts 'null'")
      output, status = run_reader(support, root)

      expect(status.exitstatus).to eq(1), output
      expect(output).to include("non-object JSON for app/frontend/x.ts; checked 0 (TS-07)")
    end
  end

  it "keeps --print-config in the shared reader" do
    project = File.expand_path("../..", __dir__)
    callers = Dir.glob(File.join(project, "script", "ci", "**", "*"))
                 .select { |path| File.file?(path) && File.read(path).include?("--print-config") }
                 .map { |path| path.delete_prefix("#{project}/") }

    expect(callers).to eq([ "script/ci/eslint/support.rb" ])
  end
end
