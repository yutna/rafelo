# frozen_string_literal: true

require "fileutils"
require "json"
require "stringio"
require "tmpdir"
require "rails_helper"

RSpec.describe Rafelo::Core::FakeUpstreamApp do
  def with_root
    Dir.mktmpdir("rafelo-fake-upstream-") do |root|
      File.write(File.join(root, "config_grants_placeholder"), "")
      FileUtils.mkdir_p(File.join(root, "config"))
      File.write(File.join(root, "config/grants.json"), JSON.generate("grants" => [ "api:read" ]))
      yield root
    end
  end

  def write_fixture(root, relative, payload)
    path = File.join(root, relative)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, JSON.generate(payload))
    path
  end

  def call(app, method, path)
    Rack::MockRequest.new(app).public_send(method, path)
  end

  it "serves api's index and show fixtures for GET paths with any query string" do
    with_root do |root|
      write_fixture(root, "engines/billing/spec/fixtures/upstream/api/invoices/index.json",
                    "items" => [ { "id" => "inv-1" } ])
      write_fixture(root, "engines/billing/spec/fixtures/upstream/api/invoices/show.json",
                    "data" => { "id" => "inv-1" })
      app = described_class.new(root: root, upstream: "api", upstreams: [ "api" ], out: StringIO.new)

      index = call(app, :get, "/invoices?page=2&per_page=50")
      expect(index.status).to eq(200)
      expect(JSON.parse(index.body).fetch("items").first.fetch("id")).to eq("inv-1")

      show = call(app, :get, "/invoices/inv-1")
      expect(show.status).to eq(200)
      expect(JSON.parse(show.body).dig("data", "id")).to eq("inv-1")
    end
  end

  it "never serves another upstream's fixtures, another path shape, or another method" do
    with_root do |root|
      write_fixture(root, "engines/billing/spec/fixtures/upstream/api/contacts/index.json",
                    "items" => [ { "id" => "api-contact" } ])
      write_fixture(root, "engines/billing/spec/fixtures/upstream/crm/contacts/index.json",
                    "items" => [ { "id" => "crm-contact" } ])
      app = described_class.new(root: root, upstream: "crm", upstreams: [ "api", "crm" ], out: StringIO.new)

      index = call(app, :get, "/contacts")
      expect(JSON.parse(index.body).fetch("items").first.fetch("id")).to eq("crm-contact")

      expect(call(app, :get, "/contacts/a/b").status).to eq(404)
      expect(call(app, :get, "/missing").status).to eq(404)
      expect(JSON.parse(call(app, :post, "/contacts").body).dig("error", "code")).to eq("not_found")

      api = described_class.new(root: root, upstream: "api", upstreams: [ "api", "crm" ], out: StringIO.new)
      expect(JSON.parse(call(api, :get, "/contacts").body).fetch("items").first.fetch("id")).to eq("api-contact")
    end
  end

  it "serves the first engine by name and notes differing duplicate fixtures once at start" do
    with_root do |root|
      write_fixture(root, "engines/alpha/spec/fixtures/upstream/api/contacts/index.json",
                    "items" => [ { "id" => "alpha" } ])
      write_fixture(root, "engines/zeta/spec/fixtures/upstream/api/contacts/index.json",
                    "items" => [ { "id" => "zeta" } ])
      out = StringIO.new
      app = described_class.new(root: root, upstream: "api", upstreams: [ "api" ], out: out)

      expect(JSON.parse(call(app, :get, "/contacts").body).fetch("items").first.fetch("id")).to eq("alpha")
      expect(out.string.scan("engines/alpha/spec/fixtures/upstream/api/contacts/index.json").length).to eq(1)
      expect(out.string).to include("engines/zeta/spec/fixtures/upstream/api/contacts/index.json")
    end
  end

  it "never serves core's own resource fixtures for a module request" do
    with_root do |root|
      write_fixture(root, "engines/core/spec/fixtures/upstream/api/invoices/index.json",
                    "items" => [ { "id" => "core-invoice" } ])
      write_fixture(root, "engines/sales/spec/fixtures/upstream/api/invoices/index.json",
                    "items" => [ { "id" => "sales-invoice" } ])
      app = described_class.new(root: root, upstream: "api", upstreams: [ "api" ], out: StringIO.new)

      expect(JSON.parse(call(app, :get, "/invoices").body).fetch("items").first.fetch("id")).to eq("sales-invoice")

      only_core = described_class.new(root: root, upstream: "api", upstreams: [ "api" ], out: StringIO.new)
      FileUtils.rm_rf(File.join(root, "engines/sales"))
      expect(call(only_core, :get, "/invoices").status).to eq(404)
    end
  end

  it "serves the pre-v0.94 layout only when the app has exactly one upstream" do
    with_root do |root|
      write_fixture(root, "engines/legacy/spec/fixtures/upstream/gadgets/index.json",
                    "items" => [ { "id" => "gadget" } ])
      single = described_class.new(root: root, upstream: "api", upstreams: [ "api" ], out: StringIO.new)
      expect(JSON.parse(call(single, :get, "/gadgets").body).fetch("items").first.fetch("id")).to eq("gadget")

      multiple = described_class.new(root: root, upstream: "api", upstreams: [ "api", "crm" ], out: StringIO.new)
      expect(call(multiple, :get, "/gadgets").status).to eq(404)

      subset = described_class.new(root: root, upstream: "api", upstreams: [ "api" ],
                                   all_upstreams: [ "api", "crm" ], out: StringIO.new)
      expect(call(subset, :get, "/gadgets").status).to eq(404)
    end
  end

  it "holds no module paths" do
    source = Rails.root.join("engines/core/app/models/rafelo/core/fake_upstream_app.rb").read

    expect(source).not_to match(%r{engines/[A-Za-z0-9_]+})
    expect(source).to include('@root.join("engines", "*")')
  end
end
