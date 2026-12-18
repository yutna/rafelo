require "rails_helper"
require "fileutils"
require "json"
require "tmpdir"
require Rails.root.join("engines/core/lib/generators/rafelo/base/grant_catalog")

RSpec.describe Rafelo::Generators::GrantCatalog do
  def grants_fixture(dir, grants, manifest)
    grants_path = File.join(dir, "config/grants.json")
    manifest_path = File.join(dir, "engines/billing/config/permissions.yml")
    FileUtils.mkdir_p(File.dirname(grants_path))
    FileUtils.mkdir_p(File.dirname(manifest_path))
    File.write(grants_path, JSON.pretty_generate("grants" => grants) + "\n")
    File.write(manifest_path, manifest)
    grants_path
  end

  it "adds every manifest key the fake upstream catalog is missing" do
    Dir.mktmpdir("rafelo-grant-catalog-") do |dir|
      grants_path = grants_fixture(
        dir,
        [ "billing:invoice:read" ],
        "billing:\n  invoice:\n    - read\n    - create\n  customer:\n    - read\n"
      )

      described_class.sync(dir)

      expect(JSON.parse(File.read(grants_path)).fetch("grants")).to eq(
        [
          "billing:customer:read",
          "billing:invoice:create",
          "billing:invoice:read"
        ]
      )
    end
  end

  it "leaves the catalog alone when it already has every key" do
    Dir.mktmpdir("rafelo-grant-catalog-") do |dir|
      grants_path = grants_fixture(
        dir,
        [ "billing:invoice:read" ],
        "billing:\n  invoice:\n    - read\n"
      )
      before = File.read(grants_path)

      described_class.sync(dir)

      expect(File.read(grants_path)).to eq(before)
    end
  end

  it "drops a key whose permission the manifest no longer declares" do
    Dir.mktmpdir("rafelo-grant-catalog-") do |dir|
      grants_path = grants_fixture(
        dir,
        [ "billing:invoice:read", "billing:invoice:delete" ],
        "billing:\n  invoice:\n    - read\n"
      )

      described_class.sync(dir)

      expect(JSON.parse(File.read(grants_path)).fetch("grants")).to eq([ "billing:invoice:read" ])
    end
  end

  it "keeps a grant that no manifest owns" do
    Dir.mktmpdir("rafelo-grant-catalog-") do |dir|
      grants_path = grants_fixture(
        dir,
        [ "core:existing:read", "billing:widget:read" ],
        "billing:\n  invoice:\n    - read\n"
      )

      described_class.sync(dir)

      expect(JSON.parse(File.read(grants_path)).fetch("grants")).to eq(
        [ "billing:invoice:read", "core:existing:read" ]
      )
    end
  end

  it "raises on a malformed manifest and leaves the catalog alone" do
    Dir.mktmpdir("rafelo-grant-catalog-") do |dir|
      grants_path = grants_fixture(
        dir,
        [ "billing:invoice:read" ],
        "billing:\n  invoice: read\n"
      )
      before = File.read(grants_path)

      expect { described_class.sync(dir) }
        .to raise_error(Rafelo::Core::PermissionManifest::Invalid, /PM3/)
      expect(File.read(grants_path)).to eq(before)
    end
  end

  it "raises a named error on malformed JSON and leaves the catalog alone" do
    Dir.mktmpdir("rafelo-grant-catalog-") do |dir|
      grants_path = grants_fixture(
        dir,
        [ "billing:invoice:read" ],
        "billing:\n  invoice:\n    - read\n"
      )
      File.write(grants_path, "{not json\n")

      expect { described_class.sync(dir) }
        .to raise_error(
          Rafelo::Generators::GrantCatalog::Malformed,
          %r{config/grants\.json is malformed: .*restore the valid file or fix it and run npm run permissions:generate \(BE-03\)}
        )
      expect(File.read(grants_path)).to eq("{not json\n")
    end
  end

  it "raises a named error on a missing or wrong-shaped grants member" do
    [ "{}\n", "[]\n", "{\"grants\":\"billing:invoice:read\"}\n", "{\"grants\":[1]}\n" ].each do |content|
      Dir.mktmpdir("rafelo-grant-catalog-") do |dir|
        grants_path = grants_fixture(
          dir,
          [ "billing:invoice:read" ],
          "billing:\n  invoice:\n    - read\n"
        )
        File.write(grants_path, content)

        expect { described_class.sync(dir) }
          .to raise_error(
            Rafelo::Generators::GrantCatalog::Malformed,
            /config\/grants\.json is malformed: .*restore the valid file or fix it and run npm run permissions:generate \(BE-03\)/
          )
        expect(File.read(grants_path)).to eq(content)
      end
    end
  end

  it "raises a named error when config/grants.json is missing" do
    Dir.mktmpdir("rafelo-grant-catalog-") do |dir|
      manifest_path = File.join(dir, "engines/billing/config/permissions.yml")
      FileUtils.mkdir_p(File.dirname(manifest_path))
      File.write(manifest_path, "billing:\n  invoice:\n    - read\n")

      expect { described_class.sync(dir) }
        .to raise_error(
          Rafelo::Generators::GrantCatalog::Malformed,
          /config\/grants\.json is malformed: file is missing; restore the valid file or fix it and run npm run permissions:generate \(BE-03\)/
        )
      expect(File).not_to exist(File.join(dir, "config/grants.json"))
    end
  end

  it "keeps the document's other top-level keys and their order" do
    Dir.mktmpdir("rafelo-grant-catalog-") do |dir|
      grants_path = File.join(dir, "config/grants.json")
      manifest_path = File.join(dir, "engines/billing/config/permissions.yml")
      FileUtils.mkdir_p(File.dirname(grants_path))
      FileUtils.mkdir_p(File.dirname(manifest_path))
      File.write(grants_path, JSON.pretty_generate(
        "generated" => [ "example_orders:order:read" ],
        "grants" => [ "billing:invoice:read" ],
        "custom" => { "note" => "app-owned" }
      ) + "\n")
      File.write(manifest_path, "billing:\n  invoice:\n    - read\n    - create\n")

      described_class.sync(dir)

      document = JSON.parse(File.read(grants_path))
      expect(document.keys).to eq(%w[generated grants custom])
      expect(document.fetch("grants")).to eq([ "billing:invoice:create", "billing:invoice:read" ])
      expect(document.fetch("generated")).to eq([ "example_orders:order:read" ])
      expect(document.fetch("custom")).to eq("note" => "app-owned")
    end
  end
end
