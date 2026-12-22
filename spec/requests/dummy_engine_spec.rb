require "rails_helper"

require Rails.root.join("engines/core/spec/dummy_engine/lib/dummy_engine")

RSpec.describe "Dummy engine", type: :request do
  def page_body
    get "/en/dummy/widgets", headers: auth_headers
    JSON.parse(response.body[/<script[^>]*data-page="app"[^>]*>(.*?)<\/script>/m, 1])
  end

  it "renders the full envelope through a test-only engine" do
    page = page_body

    expect(response).to have_http_status(:ok)
    expect(page.dig("props", "data", "message")).to eq("dummy")
    expect(page["props"].keys).to contain_exactly(
      "data", "meta", "query", "pagination", "can", "auth", "app", "nav", "errors", "trace"
    )
  end

  it "raises when a page key is missing or a shared key is added" do
    expect { get "/en/dummy/missing_key", headers: auth_headers }.to raise_error(ArgumentError, /page props must be exactly/)
    expect { get "/en/dummy/extra_key", headers: auth_headers }.to raise_error(ArgumentError, /page props must be exactly/)
  end

  it "renders the shared error page for a denial" do
    get "/th/dummy/denied", headers: auth_headers.merge("X-Inertia" => "true", "X-Inertia-Version" => Rafelo::Core::AssetVersion.call)

    expect(response).to have_http_status(:forbidden)
    expect(JSON.parse(response.body).dig("props", "data", "code")).to eq("auth.forbidden")
  end

  it "reaches the upstream after skip_authorization then gateway" do
    stub_upstream(:get, "/invoices/1", fixture: "invoices/show.json", base_url: "http://localhost:4000")

    get "/en/dummy/widgets/via_gateway", headers: auth_headers

    expect(response).to have_http_status(:ok)
    expect(response.body).to eq("upstream reached")
    expect(a_request(:get, "http://localhost:4000/invoices/1")).to have_been_made.once
  end

  it "marks exactly the serving module current on a list page with a query string" do
    stub_nav_modules do
      nav = nav_for("/en/dummy/widgets?page=2")

      expect(nav.map { |entry| entry["key"] }).to contain_exactly("dummy", "dummy_other")
      expect(nav.select { |entry| entry["current"] }.map { |entry| entry["key"] }).to eq([ "dummy" ])
    end
  end

  it "does not mark a module whose path shares a prefix at no slash boundary" do
    stub_nav_modules do
      nav = nav_for("/en/dummy_other/widgets?page=2")

      expect(nav.select { |entry| entry["current"] }.map { |entry| entry["key"] }).to eq([ "dummy_other" ])
    end
  end

  it "carries translated flash at the page level, never in props" do
    get "/en/dummy/flash", headers: auth_headers
    expect(response).to have_http_status(:see_other)

    follow_redirect(auth_headers.fetch("Cookie"))
    page = JSON.parse(response.body[/<script[^>]*data-page="app"[^>]*>(.*?)<\/script>/m, 1])
    expect(page.dig("flash", "notice")).to eq("Dummy notice")
    expect(page["props"]).not_to have_key("flash")
  end

  def nav_for(path)
    get path, headers: auth_headers(grants: %w[dummy:widget:read dummy_other:widget:read])
    expect(response).to have_http_status(:ok)
    page = JSON.parse(response.body[/<script[^>]*data-page="app"[^>]*>(.*?)<\/script>/m, 1])
    page.dig("props", "nav")
  end

  def stub_nav_modules
    entries = [
      [ :dummy, "/dummy", 90 ],
      [ :dummy_other, "/dummy_other", 91 ]
    ].map do |key, path, order|
      Rafelo::Core::Modules::Entry.new(
        key: key,
        engine: DummyEngine::Engine,
        path: path,
        permission_prefixes: [ key.to_s ],
        legacy_paths: {},
        nav: { order: order, label_key: "#{key}.nav.title", icon: "folder" },
        flag: nil
      )
    end
    allow(Rafelo::Core::Modules).to receive(:all).and_return(entries)
    yield
  end
end
