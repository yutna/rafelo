require "rails_helper"

RSpec.describe Rafelo::Core::MediaTypeMiddleware do
  let(:downstream) { ->(env) { [ 200, {}, [ env["HTTP_ACCEPT"].to_s + env["CONTENT_TYPE"].to_s ] ] } }
  let(:middleware) { described_class.new(downstream) }

  def env_for(headers)
    Rack::MockRequest.env_for("/en", headers)
  end

  it "drops an Accept header with invalid bytes instead of raising" do
    env = env_for("HTTP_ACCEPT" => "\xE0\xA4".dup.force_encoding("UTF-8"))

    status, _, body = middleware.call(env)

    expect(status).to eq(200)
    expect(body).to eq([ "" ])
  end

  it "drops a Content-Type header with invalid bytes instead of raising" do
    env = env_for("CONTENT_TYPE" => "\xE0\xA4".dup.force_encoding("UTF-8"))

    status, _, body = middleware.call(env)

    expect(status).to eq(200)
    expect(body).to eq([ "" ])
  end

  it "drops a binary media header whose bytes do not parse" do
    env = env_for("HTTP_ACCEPT" => "\xE0\xA4".b, "CONTENT_TYPE" => "\xE0\xA4".b)

    status, _, body = middleware.call(env)

    expect(status).to eq(200)
    expect(body).to eq([ "" ])
  end

  it "keeps a valid header" do
    env = env_for("HTTP_ACCEPT" => "application/json", "CONTENT_TYPE" => "application/json")

    _, _, body = middleware.call(env)

    expect(body).to eq([ "application/jsonapplication/json" ])
  end
end
