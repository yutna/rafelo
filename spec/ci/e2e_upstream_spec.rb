# frozen_string_literal: true

require "fileutils"
require "json"
require "tmpdir"
require "rails_helper"

# GEN-08: the examples are removable, so the e2e upstream must boot and serve
# core's sign-in without the example_orders engine (and its orders fixtures).
# TS-03: it also serves any engine's recorded module fixtures by REST path, so
# a generated module page works in the CSP smoke.
RSpec.describe "script/ci/e2e_upstream.ru" do
  def copy_app(root)
    FileUtils.mkdir_p(File.join(root, "script/ci"))
    FileUtils.mkdir_p(File.join(root, "engines/core/app/models/rafelo/core"))
    FileUtils.mkdir_p(File.join(root, "engines/core/spec/fixtures/upstream/api/auth"))
    FileUtils.mkdir_p(File.join(root, "config"))
    FileUtils.cp(Rails.root.join("script/ci/e2e_upstream.ru"),
                 File.join(root, "script/ci/e2e_upstream.ru"))
    FileUtils.cp(Rails.root.join("engines/core/app/models/rafelo/core/fake_upstream_app.rb"),
                 File.join(root, "engines/core/app/models/rafelo/core/fake_upstream_app.rb"))
    FileUtils.cp(Rails.root.join("engines/core/spec/fixtures/upstream/api/auth/sign_in.json"),
                 File.join(root, "engines/core/spec/fixtures/upstream/api/auth/sign_in.json"))
    FileUtils.cp(Rails.root.join("config/grants.json"), File.join(root, "config/grants.json"))
  end

  def write_json(path, payload)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, JSON.generate(payload))
  end

  it "boots, signs in and serves recorded module fixtures without example_orders" do
    Dir.mktmpdir("rafelo-e2e-upstream-") do |root|
      copy_app(root)
      write_json(File.join(root, "engines/billing/spec/fixtures/upstream/api/invoices/index.json"),
                 "items" => [ { "id" => "inv-1" } ], "pagination" => { "total" => 1 })
      write_json(File.join(root, "engines/billing/spec/fixtures/upstream/api/invoices/show.json"),
                 "data" => { "id" => "inv-1", "number" => "INV-1" })

      app = Rack::Builder.parse_file(File.join(root, "script/ci/e2e_upstream.ru"))
      request = Rack::MockRequest.new(app)

      expect(request.get("/__health").status).to eq(200)
      expect(request.post("/__reset").status).to eq(200)
      expect(request.get("/orders").status).to eq(404)

      sign_in = request.post("/auth/sign_in")
      expect(sign_in.status).to eq(200)
      payload = JSON.parse(sign_in.body)
      expect(payload.fetch("grants"))
        .to eq(JSON.parse(File.read(File.join(root, "config/grants.json"))).fetch("grants"))
      expect(payload.fetch("viewer")).to be_a(Hash)

      index = request.get("/invoices")
      expect(index.status).to eq(200)
      expect(JSON.parse(index.body).fetch("items").first.fetch("id")).to eq("inv-1")

      show = request.get("/invoices/inv-1")
      expect(show.status).to eq(200)
      expect(JSON.parse(show.body).dig("data", "id")).to eq("inv-1")

      expect(request.get("/missing").status).to eq(404)
    end
  end

  it "answers the stateful orders flow when example_orders fixtures are present (EU6)" do
    Dir.mktmpdir("rafelo-e2e-upstream-") do |root|
      copy_app(root)
      write_json(File.join(root, "engines/example_orders/spec/fixtures/upstream/api/orders/index.json"),
                 "items" => [
                   { "id" => "order-1", "status" => "open", "version" => 1,
                     "customer" => { "name" => "Ada" } }
                 ])
      write_json(File.join(root, "engines/example_orders/spec/fixtures/upstream/api/orders/show.json"),
                 "data" => { "id" => "order-1", "status" => "open", "version" => 1,
                             "customer" => { "name" => "Ada" } })

      app = Rack::Builder.parse_file(File.join(root, "script/ci/e2e_upstream.ru"))
      request = Rack::MockRequest.new(app)

      expect(request.post("/__reset").status).to eq(200)
      patched = request.patch("/orders/order-1",
                              input: JSON.generate("status" => "paid"),
                              "HTTP_IF_MATCH" => "1")
      expect(patched.status).to eq(200)
      expect(JSON.parse(request.get("/orders/order-1").body).dig("data", "status")).to eq("paid")
      orders = JSON.parse(request.get("/orders").body).fetch("items")
      expect(orders.find { |item| item["id"] == "order-1" }.fetch("status")).to eq("paid")
      expect(request.post("/__conflict").status).to eq(200)
      conflicted = request.patch("/orders/order-1",
                                 input: JSON.generate("status" => "open"),
                                 "HTTP_IF_MATCH" => "2")
      expect(conflicted.status).to eq(409)
    end
  end
end
