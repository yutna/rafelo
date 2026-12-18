# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "tmpdir"
require "rails_helper"

RSpec.describe "script/contracts/permissions" do
  let(:script) { File.expand_path("../../script/contracts/permissions", __dir__) }

  def write_manifest(root, engine, content)
    dir = File.join(root, "engines", engine, "config")
    FileUtils.mkdir_p(dir)
    File.write(File.join(dir, "permissions.yml"), content)
  end

  def write_grants(root, grants = [])
    FileUtils.mkdir_p(File.join(root, "config"))
    File.write(File.join(root, "config/grants.json"), JSON.pretty_generate("grants" => grants) + "\n")
  end

  def run_script(root, *args)
    Open3.capture3(RbConfig.ruby, script, "--root", root, *args)
  end

  it "PM1 generates every constant and fails check when a generated file is stale" do
    Dir.mktmpdir("rafelo-permissions-") do |root|
      write_manifest(root, "billing", "billing:\n  invoice: [read, create]\n")
      write_grants(root)

      out, err, status = run_script(root)
      expect(status).to be_success, err
      expect(out).to include("generated 1 manifest")

      ruby_path = File.join(root, "engines/billing/app/public/rafelo/billing/permissions.rb")
      ts_path = File.join(root, "engines/billing/app/frontend/permissions.generated.ts")
      expect(File.read(ruby_path)).to include('INVOICE_READ = "billing:invoice:read"')
      expect(File.read(ruby_path)).to include('INVOICE_CREATE = "billing:invoice:create"')
      expect(File.read(ts_path)).to include('INVOICE_READ: "billing:invoice:read"')

      run_script(root)
      _out, err, status = run_script(root, "--check")
      expect(status).to be_success, err

      File.write(ts_path, "stale\n")
      _out, err, status = run_script(root, "--check")
      expect(status).not_to be_success
      expect(err).to include("permissions.generated.ts is stale")
    end
  end

  it "PM2 accepts an empty manifest and generates empty constants" do
    Dir.mktmpdir("rafelo-permissions-") do |root|
      write_manifest(root, "billing", "billing: {}\n")
      write_grants(root)

      _out, err, status = run_script(root)
      expect(status).to be_success, err
      expect(File.read(File.join(root, "engines/billing/app/frontend/permissions.generated.ts")))
        .to include("export const Permissions = {} as const;")
    end
  end

  it "PM3/PM7/PM8/PM9/PM10/PM11 fails check with the shared message and writes nothing" do
    broken = {
      "PM3" => "billing:\n  invoice: read\n",
      "PM7" => "billing:\n  invoice: [Read]\n",
      "PM8" => "billing:\n  invoice: [read, read]\n",
      "PM9" => "billing:\n  invoice: [read]\n  invoice: [update]\n",
      "PM10" => "billing:\n  invoice_line: [read]\n  invoice: [line_read]\n",
      "PM11" => "billing:\n  invoice: [read\n"
    }
    broken.each do |row, content|
      Dir.mktmpdir("rafelo-permissions-") do |root|
        write_manifest(root, "billing", content)

        _out, err, status = run_script(root, "--check")
        expect(status).not_to be_success, "expected #{row} to fail"
        expect(err).to include("permissions: engines/billing/config/permissions.yml")
        expect(err).to include("[#{row}]")
        expect(File).not_to exist(File.join(root, "engines/billing/app/frontend/permissions.generated.ts"))
      end
    end
  end

  it "PM13 fails when a module engine has no manifest, but allows a domain engine without one" do
    Dir.mktmpdir("rafelo-permissions-") do |root|
      module_dir = File.join(root, "engines/billing/config")
      FileUtils.mkdir_p(module_dir)
      File.write(File.join(module_dir, "module.rb"), "# module\n")

      _out, err, status = run_script(root, "--check")
      expect(status).not_to be_success
      expect(err).to include("engines/billing/config/permissions.yml is missing [PM13]")
      expect(err).to include("module billing")
    end

    Dir.mktmpdir("rafelo-permissions-") do |root|
      FileUtils.mkdir_p(File.join(root, "engines/catalog/config"))
      File.write(File.join(root, "engines/catalog/config/errors.yml"), "{}\n")
      write_grants(root)

      out, err, status = run_script(root, "--check")
      expect(status).to be_success, err
      expect(out).to be_empty
      expect(err).to be_empty
    end
  end

  it "syncs config/grants.json in permissions:generate and fails check when it is stale (BE-03)" do
    Dir.mktmpdir("rafelo-permissions-") do |root|
      write_manifest(root, "billing", "billing:\n  invoice: [read, create]\n")
      FileUtils.mkdir_p(File.join(root, "config"))
      grants_path = File.join(root, "config/grants.json")
      File.write(grants_path, JSON.pretty_generate("grants" => [ "billing:invoice:read" ]) + "\n")

      _out, err, status = run_script(root, "--check")
      expect(status).not_to be_success
      expect(err).to include("config/grants.json is stale")
      expect(err).to include("npm run permissions:generate")
      expect(JSON.parse(File.read(grants_path)).fetch("grants")).to eq([ "billing:invoice:read" ])

      _out, err, status = run_script(root)
      expect(status).to be_success, err
      expect(JSON.parse(File.read(grants_path)).fetch("grants")).to eq(
        [ "billing:invoice:create", "billing:invoice:read" ]
      )

      _out, err, status = run_script(root, "--check")
      expect(status).to be_success, err
    end
  end

  it "drops stale grants when a manifest prefix declares no keys, and fails check before generate (BE-03)" do
    Dir.mktmpdir("rafelo-permissions-") do |root|
      write_manifest(root, "billing", "billing:\n  invoice: [read]\n")
      FileUtils.mkdir_p(File.join(root, "config"))
      grants_path = File.join(root, "config/grants.json")
      File.write(grants_path, JSON.pretty_generate(
        "grants" => [ "billing:invoice:read", "billing:invoice:delete", "other:thing:read" ]
      ) + "\n")

      _out, err, status = run_script(root)
      expect(status).to be_success, err
      expect(JSON.parse(File.read(grants_path)).fetch("grants")).to eq(
        [ "billing:invoice:read", "other:thing:read" ]
      )

      write_manifest(root, "billing", "billing: {}\n")
      _out, err, status = run_script(root, "--check")
      expect(status).not_to be_success
      expect(err).to include("config/grants.json is stale")
      expect(err).to include("npm run permissions:generate")
      expect(JSON.parse(File.read(grants_path)).fetch("grants")).to eq(
        [ "billing:invoice:read", "other:thing:read" ]
      )

      _out, err, status = run_script(root)
      expect(status).to be_success, err
      expect(JSON.parse(File.read(grants_path)).fetch("grants")).to eq([ "other:thing:read" ])
      _out, err, status = run_script(root, "--check")
      expect(status).to be_success, err
    end
  end

  it "fails check and generate cleanly on a malformed config/grants.json without writing generated files (BE-03)" do
    [ "{not json\n", "{}\n", "{\"grants\":\"billing:invoice:read\"}\n" ].each do |content|
      Dir.mktmpdir("rafelo-permissions-") do |root|
        write_manifest(root, "billing", "billing:\n  invoice: [read]\n")
        FileUtils.mkdir_p(File.join(root, "config"))
        grants_path = File.join(root, "config/grants.json")
        File.write(grants_path, content)

        _out, err, status = run_script(root, "--check")
        expect(status).not_to be_success
        expect(err).to include("permissions: config/grants.json is malformed")
        expect(err).to include("restore the valid file or fix it and run npm run permissions:generate (BE-03)")
        expect(File).not_to exist(File.join(root, "engines/billing/app/frontend/permissions.generated.ts"))

        out, err, status = run_script(root)
        expect(status).not_to be_success
        expect(out).to be_empty
        expect(err).to include("permissions: config/grants.json is malformed")
        expect(err).to include("restore the valid file or fix it and run npm run permissions:generate (BE-03)")
        expect(File).not_to exist(File.join(root, "engines/billing/app/frontend/permissions.generated.ts"))
        expect(File).not_to exist(File.join(root, "engines/billing/app/public/rafelo/billing/permissions.rb"))
        expect(File.read(grants_path)).to eq(content)

        File.delete(grants_path)
        out, err, status = run_script(root)
        expect(status).not_to be_success
        expect(out).to be_empty
        expect(err).to include("permissions: config/grants.json is malformed: file is missing")
        expect(File).not_to exist(grants_path)
        expect(File).not_to exist(File.join(root, "engines/billing/app/frontend/permissions.generated.ts"))
      end
    end
  end

  it "fails check and generate when config/grants.json is missing, without recreating it or writing generated files (BE-03)" do
    Dir.mktmpdir("rafelo-permissions-") do |root|
      write_manifest(root, "billing", "billing:\n  invoice: [read]\n")

      _out, err, status = run_script(root, "--check")
      expect(status).not_to be_success
      expect(err).to include("permissions: config/grants.json is malformed: file is missing")
      expect(err).to include("restore the valid file or fix it and run npm run permissions:generate (BE-03)")
      expect(File).not_to exist(File.join(root, "config/grants.json"))
      expect(File).not_to exist(File.join(root, "engines/billing/app/frontend/permissions.generated.ts"))

      out, err, status = run_script(root)
      expect(status).not_to be_success
      expect(out).to be_empty
      expect(err).to include("permissions: config/grants.json is malformed: file is missing")
      expect(err).to include("restore the valid file or fix it and run npm run permissions:generate (BE-03)")
      expect(File).not_to exist(File.join(root, "config/grants.json"))
      expect(File).not_to exist(File.join(root, "engines/billing/app/frontend/permissions.generated.ts"))
      expect(File).not_to exist(File.join(root, "engines/billing/app/public/rafelo/billing/permissions.rb"))
    end
  end
end
