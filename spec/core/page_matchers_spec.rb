require "rails_helper"
require "tmpdir"

RSpec.describe "Page matchers", type: :request do
  FakeRequest = Struct.new(:env)
  FakeResponse = Struct.new(:body, :request)

  # ARCH-11: the root file holds the defaults; a page override lives in its
  # engine's config/budgets.yml, so the root file must have no `pages:` key.
  describe "the root budgets file" do
    it "has no pages key" do
      budgets = YAML.load_file(Rails.root.join("config", "budgets.yml"))
      expect(budgets).not_to have_key("pages")
    end
  end

  # The app's routes and locale middleware were wired from the real
  # config/locales.yml at boot, so this request spec uses its default locale
  # rather than the canonical stub the other core examples get.
  def default_locale_path
    "/#{I18n.default_locale}"
  end

  def fake_response(page, env = {})
    FakeResponse.new(JSON.generate(page), FakeRequest.new(env))
  end

  describe "match_page_schema" do
    it "passes for the rendered component and page key" do
      get default_locale_path, headers: auth_headers
      page = PageMatchers.page_of(response)

      expect(fake_response(page, response.request.env)).to match_page_schema("home/index")
    end

    it "fails when the component does not match the page key" do
      get default_locale_path, headers: auth_headers
      page = PageMatchers.page_of(response)

      expect(fake_response(page, response.request.env)).not_to match_page_schema("sessions/new")
    end
  end

  describe "have_resolvable_hrefs" do
    let(:page) do
      {
        "component" => "home/index",
        "props" => {
          "data" => { "href" => "/en?page=2" },
          "nav" => [ { "path" => "/en" } ]
        }
      }
    end

    it "uses the paths recorded by Urls#built" do
      expect(fake_response(page, { "rafelo.urls_built" => [ "/en" ] })).to have_resolvable_hrefs("home/index")
    end

    it "fails when an href was not built" do
      page["props"]["data"]["href"] = "/not-built"

      expect(fake_response(page, { "rafelo.urls_built" => [ "/en" ] })).not_to have_resolvable_hrefs("home/index")
    end

    it "checks every *Href field, not only href and path" do
      page["props"]["data"]["newHref"] = "/not-built"

      expect(fake_response(page, { "rafelo.urls_built" => [ "/en" ] })).not_to have_resolvable_hrefs("home/index")

      page["props"]["data"]["newHref"] = "/en"
      expect(fake_response(page, { "rafelo.urls_built" => [ "/en" ] })).to have_resolvable_hrefs("home/index")
    end

    it "fails an absolute URL that Urls did not build" do
      page["props"]["data"]["href"] = "https://example.test/en"

      expect(fake_response(page, { "rafelo.urls_built" => [ "/en" ] })).not_to have_resolvable_hrefs("home/index")
    end

    it "fails an empty URL" do
      page["props"]["data"]["href"] = ""

      expect(fake_response(page, { "rafelo.urls_built" => [ "/en" ] })).not_to have_resolvable_hrefs("home/index")
    end

    it "resolves a contact link only when Urls built it" do
      urls = Rafelo::Core::Urls.new(locale: :en)
      page["props"]["data"]["href"] = urls.mailto("support@example.test")
      urls.app_path("/en")

      expect(fake_response(page, { "rafelo.urls_built" => urls.built })).to have_resolvable_hrefs("home/index")
      expect(fake_response(page, { "rafelo.urls_built" => [ "/en" ] })).not_to have_resolvable_hrefs("home/index")
    end

    it "fails without a built-URL capture" do
      expect(fake_response(page)).not_to have_resolvable_hrefs("home/index")
    end
  end

  describe "be_within_props_budget" do
    def paginated_page(per_page:, items:)
      {
        "component" => "home/index",
        "props" => {
          "data" => { "items" => items },
          "meta" => {},
          "query" => {},
          "pagination" => { "perPage" => per_page },
          "can" => {}
        }
      }
    end

    it "passes at the ListQuery maximum page size" do
      maximum = Rafelo::Core::ListQuery.max_per_page
      page = paginated_page(per_page: maximum, items: Array.new(maximum) { {} })

      expect(fake_response(page)).to be_within_props_budget("home/index")
    end

    it "fails when perPage is below the maximum" do
      page = paginated_page(per_page: 25, items: Array.new(25) { {} })

      expect(fake_response(page)).not_to be_within_props_budget("home/index")
    end

    it "fails when the list is shorter than perPage" do
      maximum = Rafelo::Core::ListQuery.max_per_page
      page = paginated_page(per_page: maximum, items: Array.new(maximum - 1) { {} })

      expect(fake_response(page)).not_to be_within_props_budget("home/index")
    end

    it "exempts a page declared paginated: false" do
      page = paginated_page(per_page: 25, items: [])
      page["props"]["pagination"] = nil

      expect(fake_response(page)).to be_within_props_budget("home/index")
    end
  end

  describe "match_policy_capabilities" do
    let(:policy_class) do
      Class.new(Rafelo::Core::BasePolicy) do
        def show? = true
        def create? = false
      end
    end

    let(:props_class) do
      policy = policy_class
      Class.new(Rafelo::Core::PageProps) do
        policy_class policy
        capability "demo:widget:show", :show?
        capability "demo:widget:create", :create?

        def envelope
          {
            data: {},
            meta: {},
            query: {},
            pagination: nil,
            can: capabilities("demo:widget:show", "demo:widget:create")
          }
        end
      end
    end

    let(:context) do
      Rafelo::Core::PageContext.new(
        viewer: Rafelo::Core::Viewer.new(id: "spec-1", name: "Spec"),
        permissions: Rafelo::Core::PermissionSet.new([]),
        flags: {},
        locale: :en,
        request_id: "request-1",
        trace_id: "trace-1",
        session_id: nil,
        urls: Rafelo::Core::Urls.new(locale: :en)
      )
    end

    let(:props) { props_class.new(context: context) }
    let(:page) { JSON.parse({ "component" => "home/index", "props" => props.to_inertia }.to_json) }
    let(:response) { fake_response(page, { "rafelo.page_props" => props }) }

    it "compares each capability with the policy and flag matrix" do
      expect(response).to match_policy_capabilities("home/index")
    end

    it "fails when an allowed capability disagrees with the policy" do
      page["props"]["can"]["widget.show"]["allowed"] = false

      expect(response).not_to match_policy_capabilities("home/index")
    end

    it "fails when the response has an extra capability" do
      page["props"]["can"]["widget.extra"] = { "allowed" => true, "reason" => nil }

      expect(response).not_to match_policy_capabilities("home/index")
    end

    it "fails without a props capture" do
      expect(fake_response(page)).not_to match_policy_capabilities("home/index")
    end
  end

  describe ".budget_for" do
    around do |example|
      Dir.mktmpdir do |dir|
        @root = Pathname(dir)
        @root.join("config").mkpath
        @root.join("config/budgets.yml").write(YAML.dump(
          "defaults" => {
            "sql_queries_per_request" => 12,
            "upstream_calls_per_request" => { "api" => 3 },
            "props_bytes" => 65_536
          }
        ))
        example.run
      end
    end

    def write_engine_budget(engine, pages, contract_pages: pages.keys)
      @root.join("engines", engine, "config").mkpath
      @root.join("engines", engine, "config/budgets.yml").write(YAML.dump("pages" => pages))
      contract_pages.each do |key|
        contract = @root.join("engines", engine, "config/contracts/pages", "#{key.delete_prefix("#{engine}/")}.json")
        contract.dirname.mkpath
        contract.write("{}\n")
      end
    end

    it "merges a page override over the root defaults" do
      write_engine_budget(
        "example_orders",
        { "example_orders/orders/index" => {
          "sql_queries_per_request" => 6,
          "upstream_calls_per_request" => { "api" => 2 }
        } }
      )

      budget = PageMatchers.budget_for("example_orders/orders/index", root: @root)

      expect(budget["sql_queries_per_request"]).to eq(6)
      expect(budget["upstream_calls_per_request"]).to eq("api" => 2)
      expect(budget["props_bytes"]).to eq(65_536)
    end

    it "keeps a props override for that page only" do
      write_engine_budget("example_orders", { "example_orders/orders/index" => { "props_bytes" => 98_304 } })

      expect(PageMatchers.budget_for("example_orders/orders/index", root: @root)["props_bytes"]).to eq(98_304)
      expect(PageMatchers.budget_for("example_orders/orders/show", root: @root)["props_bytes"]).to eq(65_536)
    end

    it "raises on an unknown budget key" do
      write_engine_budget("example_orders", { "example_orders/orders/index" => { "sql_budget" => 1 } })

      expect { PageMatchers.budget_for("example_orders/orders/index", root: @root) }
        .to raise_error(ArgumentError, /unknown budget sql_budget/)
    end

    it "raises on another engine's page" do
      write_engine_budget("example_orders", { "example_customers/customers/index" => { "props_bytes" => 1 } })

      expect { PageMatchers.budget_for("example_orders/orders/index", root: @root) }
        .to raise_error(ArgumentError, /not a page of example_orders/)
    end

    it "raises when an override names no page contract" do
      write_engine_budget(
        "example_orders", { "example_orders/orders/gone" => { "props_bytes" => 1 } }, contract_pages: []
      )

      expect { PageMatchers.budget_for("example_orders/orders/gone", root: @root) }
        .to raise_error(ArgumentError, /has no page contract/)
    end
  end

  describe "within_budgets" do
    it "raises without a block" do
      expect { within_budgets.matches?(nil) }.to raise_error(ArgumentError, /needs a block/)
    end

    it "counts page calls against the named upstream budget" do
      expect {
        4.times { ActiveSupport::Notifications.instrument("upstream.call", name: :api, kind: :page) }
      }.not_to within_budgets
    end

    it "counts session refreshes separately from the page budget" do
      expect {
        4.times { ActiveSupport::Notifications.instrument("upstream.call", name: :api, kind: :refresh) }
      }.to within_budgets
    end
  end
end
