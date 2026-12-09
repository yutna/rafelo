require "rails_helper"
require "open3"

RSpec.describe "CSP boot without config/core.yml csp" do
  let(:seam) { Rails.root.join("spec/config/csp_less_core_seam.rb") }

  let(:script) do
    <<~'RUBY'
      require "rack/mock"
      app = Rails.application
      page = Rack::MockRequest.new(app).get("/up", "HTTP_HOST" => "example.com", "HTTPS" => "on")
      puts({
        setting: app.config.x.csp.report_only,
        status: page.status,
        header: page.headers["Content-Security-Policy"],
        report_only_header: page.headers["Content-Security-Policy-Report-Only"]
      }.to_json)
    RUBY
  end

  it "enforces the policy when config/core.yml has no csp key" do
    environment = {
      "RAILS_ENV" => "test",
      "RUBYOPT" => [ ENV["RUBYOPT"], "-r#{seam}" ].compact.join(" "),
      "RAILS_SEAM_GEMFILE" => Rails.root.join("Gemfile").to_s
    }
    output, error, status = Open3.capture3(environment, "bin/rails", "runner", script, chdir: Rails.root.to_s)
    raise "csp-less boot failed: #{error}" unless status.success?

    config = JSON.parse(output.lines.last)
    expect(config["status"]).to eq(200)
    expect(config["setting"]).to be(false)
    expect(config["header"]).to include("default-src 'self'")
    expect(config["report_only_header"]).to be_nil
  end
end
