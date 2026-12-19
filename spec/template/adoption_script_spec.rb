# frozen_string_literal: true

require "fileutils"
require "open3"
require "tmpdir"
require "rails_helper"

RSpec.describe "script/ci/adoption" do
  let(:path) { File.expand_path("../../script/ci/adoption", __dir__) }
  let(:script) { File.read(path) }

  it "commits the N-1 update with an explicit identity" do
    expect(script).to include('user.name="Rafelo CI"')
    expect(script).to include('user.email="ci@rafelo.invalid"')
    expect(script).to include("-c commit.gpgsign=false")
  end

  it "fails on a missing base tag instead of skipping the N-1 proof" do
    expect(script).to include('rev-parse -q --verify "refs/tags/$base_tag"')
    expect(script.index("rev-parse -q --verify")).to be < script.index("predates the template payload")
  end

  it "generates a module and a page with the N-1 generator before the update" do
    body = function_body(script, "generate_legacy_slice")
    module_call = body.index("rafelo:module legacy_check")
    page_call = body.index("rafelo:page legacy_check widgets --actions=index,new,edit")
    expect(module_call).not_to be_nil
    expect(page_call).to be > module_call

    setup_call = script.index("bin/setup --skip-server", script.index("adopting release"))
    generate_call = script.index('generate_legacy_slice "$work/smoke_shop_prev"')
    grants_call = script.index('File.join(root, "config/grants.json")', generate_call)
    update_call = script.index('bin/kernel_update "$version"', grants_call)

    expect(setup_call).to be < generate_call
    expect(generate_call).to be < grants_call
    expect(grants_call).to be < update_call
    expect(script).to include("BUNDLE_FROZEN=false bundle check")
  end

  # The leg is a function body of exactly two commands and one unconditional
  # call, so a comment block, a conditional call, or a `test`/`&&` wrapper
  # cannot hide a parked generation (GEN-02, GEN-07).
  it "keeps the generated-page leg a single unconditional call" do
    expect(script).not_to include('"0.36.0" "$base_version"')
    expect(script).not_to include("bin/rubocop -A")

    body = function_body(script, "generate_legacy_slice")
    commands = body.lines.map(&:strip).reject do |line|
      line.empty? || line.start_with?("#") || line.start_with?("local ")
    end
    expect(commands.length).to eq(2)
    expect(commands[0]).to match(%r{^\( cd "\$app" && BUNDLE_FROZEN=false bin/rails generate rafelo:module legacy_check})
    expect(commands[1]).to match(%r{^\( cd "\$app" && BUNDLE_FROZEN=false bin/rails generate rafelo:page legacy_check widgets --actions=index,new,edit})
    expect(body).not_to match(/^\s*(?:if|while|until|for|case|test)\b|^\s*\[/)
    expect(body).not_to match(/^\s*(?:&&|\|\|)/)
  end

  # #1521: a text check on the call line passed when the leg was unreachable
  # (a comment, `|| true`, an early return, or an env gate). The proof is now
  # behavioural: run_update is executed in a stubbed flow and must reach the
  # leg, and a failing leg must fail the update (GEN-07, TS-07).
  it "runs the generated-page leg and fails the update when it fails" do
    output, status, marker = run_n1_update(script)
    expect(status).to be_success, output
    expect(marker).to include("smoke_shop_prev")
    expect(output).to include("updated to 0.0.1 and passed")

    output, status, = run_n1_update(script, "LEG_FAIL" => "true")
    expect(status).not_to be_success
    expect(output).not_to include("updated to 0.0.1 and passed")
  end

  it "catches a parked generated-page leg" do
    call = 'generate_legacy_slice "$work/smoke_shop_prev"'
    anchor = /^(\s*)generate_legacy_slice "\$work\/smoke_shop_prev"$/

    mutations = {
      "a comment" => script.sub(anchor) { "#{Regexp.last_match(1)}# #{call}" },
      "an early return" => script.sub(anchor) { "  return 0\n#{Regexp.last_match(1)}#{call}" },
      "an env gate" => script.sub(anchor) do
        "  if [ -z \"${RUN_LEGACY_LEG:-}\" ]; then\n    return 0\n  fi\n#{Regexp.last_match(1)}#{call}"
      end
    }

    mutations.each do |name, text|
      output, status, marker = run_n1_update(text)
      expect(status).to be_success, "#{name} failed early: #{output}"
      expect(marker).to be_empty, "#{name} ran the leg"
    end
  end

  # The behavioural run calls run_update directly; the dispatcher that CI uses
  # (`script/ci/adoption update`) must still reach it (GEN-07, TS-07).
  it "dispatches the update proof from main" do
    expect(script).to match(/^\s*update\) run_update ;;$/)
    expect(script).to match(/^\s*all\)\n\s*run_current\n\s*run_update\n\s*;;$/)
  end

  it "runs the documented rails new command and checks the template commit" do
    expect(script).to include("--skip-kamal")
    expect(script).to include("--skip-solid")
    expect(script).not_to include("--skip-bundle -m")
    expect(script).not_to include('BUNDLE_GEMFILE="$repo/Gemfile"')
    expect(script).to include("assert_template_commit_clean")
  end

  # GEN-07: the documented command is the tested one. Read every document that
  # shows it and compare its flags, in order, with what the adoption script
  # runs, so a doc edit cannot drift away from the proof.
  it "runs the flags and order the documents present" do
    documented = %w[README.md docs/architecture/00_README.md docs/architecture/08_generators.md].map do |relative|
      text = File.read(File.expand_path("../../#{relative}", __dir__))
      match = text.match(/rails new \S+ ((?:-d \S+ |--\S+ )+)-m \S+/)
      expect(match).not_to be_nil, "#{relative} has no rails new command with -m"
      match[1].split.join(" ")
    end

    expect(documented.uniq.length).to eq(1), documented.inspect

    adopt = script.match(/new "\$destination" \\\n\s*(.*?)-m "\$template"/m)
    expect(adopt).not_to be_nil, "script/ci/adoption has no rails new call"
    expect(adopt[1].gsub("\\\n", " ").split.join(" ")).to eq(documented.first)
  end

  # The guard specs source the script; a sourcing caller must keep its own
  # shell options, EXIT trap, and environment (GEN-07, TS-07).
  it "sources without changing the caller's shell options or trap" do
    out, err, status = Open3.capture3(
      { "ADOPTION_SCRIPT" => path },
      "bash", "-c",
      'set +eu; before_options=$-; before_trap="$(trap -p EXIT)"; ' \
      'source "$ADOPTION_SCRIPT"; after_options=$-; after_trap="$(trap -p EXIT)"; ' \
      'type -t check_no_placeholder; type -t main; ' \
      '[ "$before_options" = "$after_options" ] && ' \
      '[ "$before_trap" = "$after_trap" ] && echo "options-trap-unchanged"'
    )

    expect(status).to be_success, err
    expect(out).to include("function\nfunction\noptions-trap-unchanged")
  end

  # #1529: a guard called from a sourcing harness must leave the caller's shell
  # options alone, and a failed git listing must fail the guard instead of
  # reading as an app with no files.
  it "keeps the caller's options after a passing guard call" do
    git_repository do |root|
      write_and_commit(root, "README.md", "clean\n")
      out, err, status = Open3.capture3(
        { "ADOPTION_SCRIPT" => path, "ADOPTION_APP" => root },
        "bash", "-c",
        'set +eu; before_options=$-; source "$ADOPTION_SCRIPT"; ' \
        'check_no_placeholder "$ADOPTION_APP" all; ' \
        'after_options=$-; ' \
        'false; later=$?; ' \
        '[ "$before_options" = "$after_options" ] && [ "$later" -ne 0 ] && echo "options-unchanged"'
      )
      expect(status).to be_success, err
      expect(out).to include("options-unchanged")
    end
  end

  it "fails the guard and keeps the caller when git cannot list files" do
    Dir.mktmpdir("rafelo-not-a-repo-") do |root|
      out, err, status = Open3.capture3(
        { "ADOPTION_SCRIPT" => path, "ADOPTION_APP" => root },
        "bash", "-c",
        'set +eu; before_options=$-; source "$ADOPTION_SCRIPT"; ' \
        'check_no_placeholder "$ADOPTION_APP" all; guard_status=$?; ' \
        'after_options=$-; ' \
        'false; later=$?; ' \
        '[ "$before_options" = "$after_options" ] && [ "$later" -ne 0 ] && ' \
        'echo "guard-status=$guard_status options-unchanged"'
      )
      expect(status).to be_success, err
      expect(out).to include("guard-status=1 options-unchanged")
      expect(err).to include("cannot list tracked files")
    end
  end

  # #1867: a failed placeholder or namespace guard returns 1 instead of
  # exiting the sourcing shell.
  it "returns 1 without exiting the caller on placeholder and namespace matches" do
    {
      "placeholder path" => [ "acme.md", "clean\n" ],
      "placeholder text" => [ "README.md", "acme\n" ],
      "kernel namespace" => [ "app/example.rb", "Rafelo::Example\n" ]
    }.each do |name, (relative, content)|
      git_repository do |root|
        write_and_commit(root, relative, content)
        out, err, status = Open3.capture3(
          { "ADOPTION_SCRIPT" => path, "ADOPTION_APP" => root },
          "bash", "-c",
          'source "$ADOPTION_SCRIPT"; set +e; ' \
          'check_no_placeholder "$ADOPTION_APP" all; guard_status=$?; ' \
          'false; later=$?; echo "continued guard_status=$guard_status later=$later"'
        )

        expect(status).to be_success, "#{name}: #{err}"
        expect(out).to include("continued guard_status=1 later=1"), name
      end
    end
  end

  it "fails when the template leaves a modified or untracked file" do
    git_repository do |root|
      write_and_commit(root, "README.md", "clean\n")
      _out, err, status = run_template_commit_check(root)
      expect(status).to be_success, err
    end

    git_repository do |root|
      write_and_commit(root, "README.md", "clean\n")
      File.write(File.join(root, "README.md"), "changed\n")
      _out, err, status = run_template_commit_check(root)
      expect(status).not_to be_success
      expect(err).to include("rails new changed the template's initial commit")
    end

    git_repository do |root|
      write_and_commit(root, "README.md", "clean\n")
      File.write(File.join(root, "untracked.txt"), "left behind\n")
      _out, err, status = run_template_commit_check(root)
      expect(status).not_to be_success
      expect(err).to include("untracked.txt")
    end
  end

  it "renders the refreshed examples with the app namespace" do
    expect(script).to include("RafeloTemplate.render_examples!")
    expect(script).not_to include('cp -R "$current_src/engines/$example"')
  end

  it "checks the app namespace across the whole N-1 app except app-owned docs" do
    expect(script).to include('gate "$work/smoke_shop_prev" examples')
    expect(script).to include('paths=(. ":(exclude)docs/architecture")')
    expect(script).to include('"${paths[@]}"')
    expect(script).to include("docs/architecture")
    expect(script).not_to include("paths=(spec/core engines/example_*")
  end

  it "fails closed when git cannot read or search the app" do
    expect(script).to include('"$status" -gt 1')
    expect(script).to include("cannot read the working tree")
    expect(script).to include("cannot list tracked files")
    expect(script).to include("cannot search")
  end

  def git_repository
    Dir.mktmpdir("rafelo-adoption-") do |root|
      system("git", "-C", root, "init", "--quiet", exception: true)
      system("git", "-C", root, "config", "user.name", "Adoption", exception: true)
      system("git", "-C", root, "config", "user.email", "adoption@example.invalid", exception: true)
      yield root
    end
  end

  def write_and_commit(root, relative, content)
    full = File.join(root, relative)
    FileUtils.mkdir_p(File.dirname(full))
    File.write(full, content)
    system("git", "-C", root, "add", relative, exception: true)
    # A host with commit signing enabled but no usable key must not fail the
    # fixture setup; the reference commits pass the flag explicitly too.
    system("git", "-c", "commit.gpgsign=false", "-C", root, "commit", "--quiet",
           "-m", "fixture", exception: true)
  end

  def run_guard(root, scope)
    env = { "ADOPTION_SCRIPT" => path, "ADOPTION_APP" => root, "ADOPTION_SCOPE" => scope }
    Open3.capture3(
      env, "bash", "-c",
      'source "$ADOPTION_SCRIPT"; check_no_placeholder "$ADOPTION_APP" "$ADOPTION_SCOPE"'
    )
  end

  def run_template_commit_check(root)
    Open3.capture3(
      { "ADOPTION_SCRIPT" => path, "ADOPTION_APP" => root },
      "bash", "-c",
      'source "$ADOPTION_SCRIPT"; assert_template_commit_clean "$ADOPTION_APP"'
    )
  end

  # #826, #1867: prove the caller's status branch, not only git_matches: a
  # git that lists files but cannot search must fail the guard with 1 without
  # exiting the sourcing shell.
  it "returns 1 and keeps the caller when git cannot search for either pattern" do
    %w[acme Rafelo::Example].each do |pattern|
      Dir.mktmpdir("rafelo-fake-git-") do |bin_dir|
        Dir.mktmpdir("rafelo-placeholder-") do |root|
          fake_git = File.join(bin_dir, "git")
          File.write(fake_git, <<~SH)
            #!/usr/bin/env bash
            for argument in "$@"; do
              if [ "$argument" = "grep" ]; then
                case "$*" in
                  *#{pattern}*) echo "fatal: cannot search" >&2; exit 2 ;;
                  *) exit 1 ;;
                esac
              fi
            done
            printf '%s\n' "README.md"
          SH
          FileUtils.chmod(0o755, fake_git)

          env = {
            "ADOPTION_SCRIPT" => path,
            "ADOPTION_APP" => root,
            "ADOPTION_SCOPE" => "examples",
            "PATH" => "#{bin_dir}:#{ENV.fetch("PATH", "")}"
          }
          out, err, status = Open3.capture3(
            env, "bash", "-c",
            'source "$ADOPTION_SCRIPT"; set +e; ' \
            'check_no_placeholder "$ADOPTION_APP" "$ADOPTION_SCOPE"; guard_status=$?; ' \
            'echo "continued guard_status=$guard_status"'
          )

          expect(status).to be_success, "#{pattern}: #{err}"
          expect(out).to include("continued guard_status=1"), pattern
          expect(err).to include("cannot search")
        end
      end
    end
  end

  it "finds a kernel example namespace anywhere in the app and skips app-owned docs" do
    git_repository do |root|
      write_and_commit(root, "docs/architecture/example.md", "Rafelo::Example\n")
      _out, err, status = run_guard(root, "examples")
      expect(status).to be_success, err
    end

    git_repository do |root|
      write_and_commit(root, "app/models/example.rb", "Rafelo::Example\n")
      _out, err, status = run_guard(root, "examples")
      expect(status).not_to be_success
      expect(err).to include("example engine kept the kernel namespace")
    end
  end

  it "reports a git search error as status 2, not as no match" do
    Dir.mktmpdir("rafelo-not-a-repo-") do |root|
      out, err, status = Open3.capture3(
        { "ADOPTION_SCRIPT" => path, "ADOPTION_APP" => root },
        "bash", "-c",
        'source "$ADOPTION_SCRIPT"; set +e; git_matches "$ADOPTION_APP" x .; echo "status=$?"'
      )
      expect(status).to be_success
      expect(out).to include("status=2")
      expect(err).to include("cannot search")
    end
  end

  def function_body(text, name)
    start = text.index(/^#{Regexp.escape(name)}\(\) \{$/)
    expect(start).not_to be_nil
    first_line = text.index("\n", start)
    finish = text.index(/^\}$/, first_line)
    expect(finish).not_to be_nil
    text[(first_line + 1)...finish]
  end

  N1_HARNESS = <<~BASH
    set -euo pipefail
    source "$ADOPTION_SCRIPT"
    repo="$ADOPTION_REPO"
    work="$ADOPTION_WORK"
    current_src="$ADOPTION_CURRENT"
    version="0.0.1"
    base_version="0.0.0"
    base_tag="v0.0.0"
    ruby_bin="true"
    rails_bin="true"
    archive() { mkdir -p "$2/template"; printf 'x\\n' > "$2/template/template.rb"; }
    adopt() {
      mkdir -p "$2/bin" "$2/config"
      printf '#!/bin/sh\\nexit 0\\n' > "$2/bin/setup"; chmod +x "$2/bin/setup"
      printf '#!/bin/sh\\nexit 0\\n' > "$2/bin/kernel_update"; chmod +x "$2/bin/kernel_update"
      printf '{"grants":[]}\\n' > "$2/config/grants.json"
    }
    assert_template_commit_clean() { :; }
    generate_legacy_slice() {
      printf '%s\\n' "$1" >> "$LEG_MARKER"
      if [ "${LEG_FAIL:-}" = "true" ]; then return 1; fi
    }
    gate() { :; }
    run_update
  BASH

  def run_n1_update(text, environment = {})
    Dir.mktmpdir("rafelo-n1-") do |root|
      marker_path = File.join(root, "leg-ran")
      script_path = File.join(root, "adoption")
      File.write(script_path, text)
      repo = File.join(root, "repo")
      work = File.join(root, "work")
      current = File.join(root, "current")
      bin = File.join(root, "bin")
      [ repo, work, current, bin ].each { |directory| FileUtils.mkdir_p(directory) }
      %w[Gemfile Gemfile.lock .ruby-version mise.toml].each do |name|
        File.write(File.join(current, name), "")
      end
      FileUtils.mkdir_p(File.join(current, "script", "ci"))
      File.write(File.join(current, "script", "ci", "kernel_update"), "")
      %w[git bundle].each do |name|
        File.write(File.join(bin, name), "#!/bin/sh\nexit 0\n")
        File.chmod(0o755, File.join(bin, name))
      end

      Open3.capture2e(
        {
          "ADOPTION_SCRIPT" => script_path,
          "ADOPTION_REPO" => repo,
          "ADOPTION_WORK" => work,
          "ADOPTION_CURRENT" => current,
          "LEG_MARKER" => marker_path,
          "PATH" => "#{bin}:#{ENV.fetch("PATH", "")}"
        }.merge(environment),
        "bash", "-c", N1_HARNESS
      ).tap do
        output, status = _1
        return [ output, status, File.exist?(marker_path) ? File.read(marker_path) : "" ]
      end
    end
  end
end
