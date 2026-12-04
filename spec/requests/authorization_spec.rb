require "rails_helper"

class AuthorizationProbeGateway < Rafelo::Core::Gateway
  upstream :api
  token :viewer

  def fetch
    client.get("probe").body
  end
end

class AuthorizationProbeController < ApplicationController
  def missing
    render plain: "missing authorization"
  end

  def authorized
    authorize :home, :show?
    render plain: "authorized #{params[:foo_bar]}"
  end

  def denied
    authorize :home, :missing?
    render plain: "never"
  end

  def gateway_call
    gateway(AuthorizationProbeGateway).fetch
    render plain: "never"
  end
end

RSpec.describe "Authorization", type: :request do
  before do
    Rails.application.routes.draw do
      scope ":locale", locale: /[a-z]{2}/ do
        get "/probe/missing", to: "authorization_probe#missing"
        get "/probe/authorized", to: "authorization_probe#authorized"
        get "/probe/denied", to: "authorization_probe#denied"
        post "/probe/denied", to: "authorization_probe#denied"
        get "/probe/gateway", to: "authorization_probe#gateway_call"
      end
    end
  end

  after do
    Rails.application.reload_routes!
  end

  it "returns 403 auth.forbidden when an action forgets authorize" do
    get "/en/probe/missing", headers: auth_headers

    expect(response).to have_http_status(:forbidden)
    expect(response.parsed_body.dig("error", "code")).to eq("auth.forbidden")
    expect(response.headers["Cache-Control"]).to include("no-store")
  end

  it "renders the shared error page for an Inertia denial" do
    get "/th/probe/denied", headers: auth_headers.merge("X-Inertia" => "true", "X-Inertia-Version" => Rafelo::Core::AssetVersion.call)

    expect(response).to have_http_status(:forbidden)
    page = JSON.parse(response.body)
    expect(page["component"]).to eq("errors/show")
    expect(page.dig("props", "data", "code")).to eq("auth.forbidden")
    expect(page.dig("props", "data", "message")).to include("ไม่มีสิทธิ์")
    expect(page.dig("props", "trace")).to include("requestId", "traceId")
  end

  it "renders the shared error page for an HTML denial" do
    get "/th/probe/denied", headers: auth_headers

    expect(response).to have_http_status(:forbidden)
    expect(response.body).to include('"component":"errors/show"')
    expect(response.body).to include("ไม่มีสิทธิ์")
    expect(response.headers["Cache-Control"]).to include("no-store")
  end

  it "renders the Thai error message and both ids when authorization is denied" do
    get "/th/probe/missing", headers: auth_headers

    expect(response).to have_http_status(:forbidden)
    body = response.parsed_body.fetch("error")
    expect(body["code"]).to eq("auth.forbidden")
    expect(body["message"]).to include("ไม่มีสิทธิ์")
    expect(body["requestId"]).to be_present
    expect(body["traceId"]).to be_present
    expect(response.headers["Cache-Control"]).to include("no-store")
  end

  it "keeps a JSON denial JSON when the body carries a format field" do
    post "/en/probe/denied",
         params: { format: "html" }.to_json,
         headers: auth_headers.merge("Content-Type" => "application/json", "Accept" => "application/json")

    expect(response).to have_http_status(:forbidden)
    expect(response.parsed_body.dig("error", "code")).to eq("auth.forbidden")
    expect(response.media_type).to eq("application/json")
  end

  it "lets the URL format win over a body format field" do
    post "/en/probe/denied?format=html",
         params: { format: "json" }.to_json,
         headers: auth_headers.merge("Content-Type" => "application/json", "Accept" => "application/json")

    expect(response).to have_http_status(:forbidden)
    expect(response.media_type).to eq("text/html")
  end

  it "keeps a `.json` denial JSON when the client sends an HTML accept" do
    post "/en/probe/denied.json", headers: auth_headers.merge("Accept" => "text/html")

    expect(response).to have_http_status(:forbidden)
    expect(response.media_type).to eq("application/json")
  end

  it "keeps the JSON error body for wildcard, XHR, and other media shapes" do
    [
      { "Accept" => "*/*" },
      { "X-Requested-With" => "XMLHttpRequest" },
      { "Accept" => "application/xml" },
      { "Accept" => "text/plain" }
    ].each do |headers|
      post "/en/probe/denied", headers: auth_headers.merge(headers)

      expect(response).to have_http_status(:forbidden), "expected #{headers.inspect} to stay JSON"
      expect(response.media_type).to eq("application/json")
    end

    post "/en/probe/denied?format=xml", headers: auth_headers.merge("Accept" => "text/html")
    expect(response).to have_http_status(:forbidden)
    expect(response.media_type).to eq("application/json")
  end

  it "refuses a gateway call before authorization, without an upstream request" do
    upstream = stub_request(:get, "http://localhost:4000/probe")

    get "/en/probe/gateway", headers: auth_headers

    expect(response).to have_http_status(:forbidden)
    expect(response.body).to include("auth.forbidden")
    expect(upstream).not_to have_been_requested
  end

  it "allows an action that authorizes through its policy" do
    get "/en/probe/authorized?fooBar=probe", headers: auth_headers

    expect(response).to have_http_status(:ok)
    expect(response.body).to eq("authorized probe")
    expect(response.headers["Cache-Control"]).to include("no-store")
  end
end
