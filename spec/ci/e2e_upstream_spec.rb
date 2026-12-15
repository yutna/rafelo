# frozen_string_literal: true

require "fileutils"
require "json"
require "tmpdir"
require "rails_helper"

# GEN-08: the examples are removable, so the e2e upstream must boot and serve
# core's sign-in without the example_orders engine (and its orders fixtures).
RSpec.describe "script/ci/e2e_upstream.ru" do
  it "boots and signs in when the example_orders engine is absent" do
    Dir.mktmpdir("rafelo-e2e-upstream-") do |root|
      FileUtils.mkdir_p(File.join(root, "script/ci"))
      FileUtils.mkdir_p(File.join(root, "engines/core/spec/fixtures/upstream/api/auth"))
      FileUtils.mkdir_p(File.join(root, "config"))
      FileUtils.cp(Rails.root.join("script/ci/e2e_upstream.ru"),
                   File.join(root, "script/ci/e2e_upstream.ru"))
      FileUtils.cp(Rails.root.join("engines/core/spec/fixtures/upstream/api/auth/sign_in.json"),
                   File.join(root, "engines/core/spec/fixtures/upstream/api/auth/sign_in.json"))
      FileUtils.cp(Rails.root.join("config/grants.json"), File.join(root, "config/grants.json"))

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
    end
  end
end
