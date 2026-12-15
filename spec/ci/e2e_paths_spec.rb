# frozen_string_literal: true

require "fileutils"
require "json"
require "pathname"
require "stringio"
require "tmpdir"
require "rails_helper"

load Rails.root.join("script/ci/e2e_paths.rb")

RSpec.describe E2ePaths do
  let(:locale) { Rafelo::Core::Locales.default.to_s }

  def temp_root
    Dir.mktmpdir("rafelo-e2e-paths-") do |root|
      yield root
    end
  end

  def module_entry(key:, path: "/#{key}", routes: nil)
    routes ||= ActionDispatch::Routing::RouteSet.new
    engine = Struct.new(:routes).new(routes)
    Struct.new(:key, :path, :engine).new(key, path, engine)
  end

  it "visits module pages under the default locale, uses each resource id, and skips downloads by class" do
    temp_root do |root|
      FileUtils.mkdir_p(File.join(root, "engines/demo/spec/fixtures/upstream/api/orders"))
      File.write(File.join(root, "engines/demo/spec/fixtures/upstream/api/orders/show.json"),
                 JSON.generate("data" => { "id" => "order-1" }))
      routes = ActionDispatch::Routing::RouteSet.new
      routes.draw do
        get "orders", to: "report_exports#index"
        get "orders/new", to: "report_exports#new"
        get "orders/:id", to: "report_exports#show"
        get "orders/:id/edit", to: "report_exports#edit"
        get "downloads/:id", to: "rafelo/core/exports#show"
        root to: "report_exports#index"
      end
      entry = module_entry(key: :demo, routes: routes)
      paths = described_class.paths(modules: [ entry ], root: Pathname.new(root))

      expect(paths).to include("/#{locale}", "/#{locale}/component_catalog")
      # EP3: a module root has no trailing slash.
      expect(paths).to include("/#{locale}/demo")
      expect(paths).not_to include("/#{locale}/demo/")
      expect(paths).to include("/#{locale}/demo/orders")
      expect(paths).to include("/#{locale}/demo/orders/new")
      # EP4: the show and edit ids come from the route's own resource fixture.
      expect(paths).to include("/#{locale}/demo/orders/order-1")
      expect(paths).to include("/#{locale}/demo/orders/order-1/edit")
      # EP6: a BE-18 download controller is decided by its class, not its name.
      expect(paths.any? { |path| path.include?("/demo/downloads") }).to be(false)
    end
  end

  it "uses the configured default locale in every path (EP2)" do
    allow(Rafelo::Core::Locales).to receive(:default).and_return("th")

    paths = described_class.paths(modules: [])

    expect(paths).to eq([ "/th", "/th/component_catalog" ])
  end

  it "takes each :id route's own resource fixture id, URL-encoded (EP4)" do
    temp_root do |root|
      FileUtils.mkdir_p(File.join(root, "engines/demo/spec/fixtures/upstream/api/receipts"))
      FileUtils.mkdir_p(File.join(root, "engines/demo/spec/fixtures/upstream/api/orders"))
      File.write(File.join(root, "engines/demo/spec/fixtures/upstream/api/receipts/show.json"),
                 JSON.generate("data" => { "id" => "r 9" }))
      File.write(File.join(root, "engines/demo/spec/fixtures/upstream/api/orders/show.json"),
                 JSON.generate("data" => { "id" => "order-1" }))
      routes = ActionDispatch::Routing::RouteSet.new
      routes.draw do
        get "receipts/:id", to: "report_exports#show"
        get "orders/:id", to: "report_exports#show"
      end
      entry = module_entry(key: :demo, routes: routes)
      paths = described_class.paths(modules: [ entry ], root: Pathname.new(root))

      expect(paths).to include("/#{locale}/demo/receipts/r%209", "/#{locale}/demo/orders/order-1")
    end
  end

  it "prints and skips a route with a dynamic segment other than :id (EP5)" do
    routes = ActionDispatch::Routing::RouteSet.new
    routes.draw do
      get "orders/:order_id/items", to: "report_exports#index"
    end
    entry = module_entry(key: :nested, routes: routes)
    out = StringIO.new

    paths = described_class.paths(modules: [ entry ], out: out)

    expect(paths).to eq([ "/#{locale}", "/#{locale}/component_catalog" ])
    expect(out.string).to include("e2e: not visited: /#{locale}/nested/orders/:order_id/items (dynamic segment)")
  end

  it "visits a page controller whose name contains export (EP6)" do
    previous = Object.const_defined?(:ReportExportsController, false)
    Object.const_set(:ReportExportsController, Class.new(Rafelo::Core::BaseController)) unless previous
    routes = ActionDispatch::Routing::RouteSet.new
    routes.draw do
      get "report_exports", to: "report_exports#index"
    end
    entry = module_entry(key: :reports, routes: routes)

    paths = described_class.paths(modules: [ entry ])

    expect(paths).to include("/#{locale}/reports/report_exports")
  ensure
    Object.send(:remove_const, :ReportExportsController) unless previous
  end

  it "resolves the download controller class, not a name containing export" do
    expect(described_class.download_controller?("rafelo/core/exports")).to be(true)
    expect(described_class.download_controller?("report_exports")).to be(false)
  end
end
