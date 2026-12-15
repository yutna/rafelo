# frozen_string_literal: true

require "fileutils"
require "open3"
require "tmpdir"
require "rails_helper"

load Rails.root.join("script/ci/e2e_config.rb")

RSpec.describe E2eConfig do
  it "points the stateful upstream at its process and every other configured upstream at its mounted fake (EU1)" do
    expect(described_class.base_urls(upstreams: %w[api crm], port: 3199, upstream_port: 4199, stateful: "api")).to eq(
      "api" => "http://127.0.0.1:4199/",
      "crm" => "http://localhost:3199/core/e2e_upstreams/crm/"
    )
    expect(described_class.base_urls(upstreams: [ "api" ], port: 3199, upstream_port: 4199, stateful: nil)).to eq(
      "api" => "http://localhost:3199/core/e2e_upstreams/api/"
    )
  end

  it "finds only the pre-v0.94 fixture layout and refuses it with more than one upstream (EU5)" do
    Dir.mktmpdir("rafelo-e2e-config-") do |root|
      FileUtils.mkdir_p(File.join(root, "engines/legacy/spec/fixtures/upstream/gadgets"))
      FileUtils.mkdir_p(File.join(root, "engines/modern/spec/fixtures/upstream/api/invoices"))
      File.write(File.join(root, "engines/legacy/spec/fixtures/upstream/gadgets/index.json"), "{}")
      File.write(File.join(root, "engines/modern/spec/fixtures/upstream/api/invoices/index.json"), "{}")

      expect(described_class.legacy_dirs(root)).to eq([ "engines/legacy/spec/fixtures/upstream/gadgets" ])
      expect(described_class.legacy_errors(root, 1)).to eq([])
      errors = described_class.legacy_errors(root, 2)
      expect(errors.length).to eq(1)
      expect(errors.first).to include("engines/legacy/spec/fixtures/upstream/gadgets")
      expect(errors.first).to include("engines/<engine>/spec/fixtures/upstream/<upstream>/<resource>/")
    end
  end

  it "maps each upstream block's config ENV names to its fake base URL (EU1 compatibility)" do
    Dir.mktmpdir("rafelo-e2e-env-") do |root|
      config = File.join(root, "upstreams.yml")
      File.write(config, <<~YAML)
        default: &default
          api:
            base_url: <%= ENV.fetch("ACME_API_BASE_URL") { "http://localhost:4000" } %>
          crm:
            base_url: <%= ENV.fetch("ACME_CRM_BASE_URL") { "http://localhost:4001" } %>
      YAML
      urls = { "api" => "http://fake/api/", "crm" => "http://fake/crm/" }
      output, error, status = Open3.capture3("ruby", Rails.root.join("script/ci/e2e_upstream_env.rb").to_s,
                                              config, JSON.generate(urls))
      expect(status.success?).to be(true), error
      expect(output.lines.map(&:strip)).to contain_exactly(
        "ACME_API_BASE_URL\thttp://fake/api/",
        "ACME_CRM_BASE_URL\thttp://fake/crm/"
      )
    end
  end
end
