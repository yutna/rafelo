require "rails_helper"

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
    with_nav_modules do
      get "/en/dummy/widgets?page=2",
          headers: auth_headers(grants: %w[dummy:widget:read dummy_other:widget:read])

      page = JSON.parse(response.body[/<script[^>]*data-page="app"[^>]*>(.*?)<\/script>/m, 1])
      nav = page.dig("props", "nav")
      expect(nav.map { |entry| entry["key"] }).to contain_exactly("dummy", "dummy_other")
      expect(nav.select { |entry| entry["current"] }.map { |entry| entry["key"] }).to eq([ "dummy" ])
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

  def with_nav_modules
    Rafelo::Core::Modules.register(
      key: :dummy,
      engine: DummyEngine::Engine,
      path: "/dummy",
      permission_prefixes: [ "dummy" ],
      nav: { order: 90, label_key: "dummy.nav.title", icon: "folder" }
    )
    Rafelo::Core::Modules.register(
      key: :dummy_other,
      engine: DummyEngine::Engine,
      path: "/dummy_other",
      permission_prefixes: [ "dummy_other" ],
      nav: { order: 91, label_key: "dummy_other.nav.title", icon: "folder" }
    )
    yield
  ensure
    Rafelo::Core::Modules.reset!
  end
end
