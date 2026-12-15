require "rails_helper"
require Rails.root.join("engines/core/spec/fake_upstream_app")

RSpec.describe FakeUpstreamApp do
  it "serves a fixture from an engine by path" do
    status, _headers, body = described_class.call("PATH_INFO" => "/invoices/index.json")

    expect(status).to eq(200)
    expect(JSON.parse(body.first).dig("data", 0, "id")).to eq("inv_1")
  end

  it "serves a module fixture through its upstream folder" do
    fixture = Rails.root.join("engines/example_orders/spec/fixtures/upstream/api/orders/index.json")
    status, _headers, body = described_class.call("PATH_INFO" => "/orders/index.json")

    if fixture.file?
      expect(status).to eq(200)
      expect(JSON.parse(body.first).dig("items", 0, "id")).to eq("order-1")
    else
      expect(status).to eq(404)
    end
  end

  it "returns 404 for an unknown path and a missing upstream" do
    expect(described_class.call("PATH_INFO" => "/missing.json").first).to eq(404)
    expect(described_class.call("PATH_INFO" => "/invoices/index.json", "rafelo.upstream" => "missing").first).to eq(404)
  end

  it "holds no module paths" do
    source = Rails.root.join("engines/core/spec/fake_upstream_app.rb").read

    expect(source).not_to match(%r{engines/[A-Za-z0-9_]+})
    expect(source).to include("FIXTURE_ROOT.glob")
  end
end
