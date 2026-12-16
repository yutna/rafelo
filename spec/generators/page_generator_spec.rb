require "rails_helper"
require "tmpdir"
require Rails.root.join("engines/core/lib/generators/rafelo/page_generator")

RSpec.describe Rafelo::Generators::PageGenerator do
  let(:generator_class) do
    Class.new(described_class) do
      private

      def post_write; end
    end
  end

  it "does not expose the post-write escape hatch" do
    expect(described_class.class_options).not_to have_key(:skip_post_write) # see #288
  end

  it "refuses a resource the module already has without adding files" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/billing/config"))
      routes = "Rafelo::Billing::Engine.routes.draw do\n  resources :widgets\nend\n"
      File.write(root.join("engines/billing/config/routes.rb"), routes)

      expect {
        begin
          generator_class.start([ "billing", "widgets" ], destination_root: dir)
        rescue SystemExit, Thor::Error
          nil
        end
      }.not_to change { Dir[root.join("**/*")].sort }

      expect(File.read(root.join("engines/billing/config/routes.rb"))).to eq(routes)
    end
  end

  it "stops on a malformed permissions manifest without writing any file" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/billing/config"))
      File.write(root.join("engines/billing/config/permissions.yml"), "billing:\n  invoice: read\n")
      before = Dir[root.join("**/*")].sort

      expect {
        generator_class.new([ "billing", "widgets" ], {}, destination_root: dir).create_page
      }.to raise_error(Thor::Error, /PM3/)
      expect(Dir[root.join("**/*")].sort).to eq(before)
    end
  end

  it "refuses when page artifacts already exist even without a route entry" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/billing/config"))
      FileUtils.mkdir_p(root.join("engines/billing/app/frontend/pages/widgets"))
      routes = "Rafelo::Billing::Engine.routes.draw do\nend\n"
      File.write(root.join("engines/billing/config/routes.rb"), routes)

      expect {
        begin
          generator_class.start([ "billing", "widgets" ], destination_root: dir)
        rescue SystemExit, Thor::Error
          nil
        end
      }.not_to change { Dir[root.join("**/*")].sort }

      expect(File.read(root.join("engines/billing/config/routes.rb"))).to eq(routes)
    end
  end

  it "refuses when gateway, props, or fixture artifacts already exist" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/billing/config"))
      FileUtils.mkdir_p(root.join("engines/billing/app/gateways/rafelo/billing"))
      File.write(root.join("engines/billing/app/gateways/rafelo/billing/widgets_gateway.rb"), "# existing\n")
      routes = "Rafelo::Billing::Engine.routes.draw do\nend\n"
      File.write(root.join("engines/billing/config/routes.rb"), routes)
      before = Dir[root.join("**/*")].sort.map { |p| [ p, File.file?(p) ? File.binread(p) : :dir ] }

      expect {
        begin
          generator_class.start([ "billing", "widgets" ], destination_root: dir)
        rescue SystemExit, Thor::Error
          nil
        end
      }.not_to raise_error

      after = Dir[root.join("**/*")].sort.map { |p| [ p, File.file?(p) ? File.binread(p) : :dir ] }
      expect(after).to eq(before)
      expect(File.read(root.join("engines/billing/config/routes.rb"))).to eq(routes)
    end
  end

  it "rolls back generated files when a write step fails" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/billing/config/locales"))
      FileUtils.mkdir_p(root.join("engines/billing/config/contracts"))
      File.write(root.join("engines/billing/config/routes.rb"), "Rafelo::Billing::Engine.routes.draw do\nend\n")
      File.write(root.join("engines/billing/config/permissions.yml"), "--- {}\n")
      %w[en th].each { |loc| File.write(root.join("engines/billing/config/locales/#{loc}.yml"), "#{loc}:\n  billing: {}\n") }

      failing = Class.new(generator_class) do
        private

        def write_tests
          raise "boom"
        end
      end
      before = Dir[root.join("**/*")].select { |p| File.file?(p) }.sort

      expect {
        begin
          failing.start([ "billing", "widgets" ], destination_root: dir)
        rescue SystemExit, Thor::Error
          nil
        end
      }.not_to raise_error

      after = Dir[root.join("**/*")].select { |p| File.file?(p) }.sort
      expect(after).to eq(before)
      expect(File.read(root.join("engines/billing/config/routes.rb"))).to eq("Rafelo::Billing::Engine.routes.draw do\nend\n")
    end
  end

  it "adds root route for the module's first index page" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/billing/config/locales"))
      FileUtils.mkdir_p(root.join("engines/billing/config/contracts"))
      File.write(root.join("engines/billing/config/routes.rb"), "Rafelo::Billing::Engine.routes.draw do\nend\n")
      File.write(root.join("engines/billing/config/permissions.yml"), "--- {}\n")
      %w[en th].each { |loc| File.write(root.join("engines/billing/config/locales/#{loc}.yml"), "#{loc}:\n  billing: {}\n") }

      generator_class.start([ "billing", "widgets" ], destination_root: dir)

      routes = File.read(root.join("engines/billing/config/routes.rb"))
      expect(routes).to include('root to: "widgets#index"')
      expect(routes).to include("resources :widgets")
    end
  end

  it "generates a show slice with props, frontend files, and request spec" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/billing/config/locales"))
      FileUtils.mkdir_p(root.join("engines/billing/config/contracts"))
      File.write(root.join("engines/billing/config/routes.rb"), "Rafelo::Billing::Engine.routes.draw do\nend\n")
      File.write(root.join("engines/billing/config/permissions.yml"), "--- {}\n")
      %w[en th].each { |loc| File.write(root.join("engines/billing/config/locales/#{loc}.yml"), "#{loc}:\n  billing: {}\n") }

      generator_class.start([ "billing", "widgets", "--actions=show" ], destination_root: dir)

      expect(root.join("engines/billing/app/controllers/rafelo/billing/widgets_controller.rb").read).to include("def show")
      expect(root.join("engines/billing/app/props/rafelo/billing/widgets_show_props.rb")).to exist
      expect(root.join("engines/billing/app/props/rafelo/billing/widgets_index_props.rb")).not_to exist
      expect(root.join("engines/billing/app/frontend/pages/widgets/show.tsx")).to exist
      expect(root.join("engines/billing/app/frontend/pages/widgets/show.schema.ts")).to exist
      expect(root.join("engines/billing/app/frontend/screens/widgets/show_screen.tsx")).to exist
      expect(root.join("engines/billing/app/frontend/pages/widgets/index.tsx")).not_to exist
      request_spec = root.join("engines/billing/spec/requests/widgets_spec.rb").read
      expect(request_spec).to include('renders the show page contract')
      expect(request_spec).to include('match_page_schema("billing/widgets/show")')
      expect(request_spec).not_to include('renders the index page contract')
    end
  end

  it "does not link a show-only page to a missing index route" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/billing/config/locales"))
      FileUtils.mkdir_p(root.join("engines/billing/config/contracts"))
      File.write(root.join("engines/billing/config/routes.rb"), "Rafelo::Billing::Engine.routes.draw do\nend\n")
      File.write(root.join("engines/billing/config/permissions.yml"), "--- {}\n")
      %w[en th].each { |loc| File.write(root.join("engines/billing/config/locales/#{loc}.yml"), "#{loc}:\n  billing: {}\n") }

      generator_class.start([ "billing", "widgets", "--actions=show" ], destination_root: dir)

      props = root.join("engines/billing/app/props/rafelo/billing/widgets_show_props.rb").read
      expect(props).to include("indexHref: nil")
      expect(props).not_to include("route(:billing, :widgets)")
      expect(root.join("engines/billing/app/frontend/pages/widgets/show.schema.ts").read).to include(
        "indexHref: hrefSchema.nullable()"
      )
      container = root.join("engines/billing/app/frontend/containers/widgets/show_container.tsx").read
      expect(container).to include("indexHref: Href | null")
      expect(container).to include("indexHref ?")
      expect(root.join("engines/billing/spec/requests/widgets_spec.rb").read).to include("renders the show page contract")
    end
  end

  it "keeps write redirects on routes the slice actually defines" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/billing/config/locales"))
      FileUtils.mkdir_p(root.join("engines/billing/config/contracts"))
      File.write(root.join("engines/billing/config/routes.rb"), "Rafelo::Billing::Engine.routes.draw do\nend\n")
      File.write(root.join("engines/billing/config/permissions.yml"), "--- {}\n")
      %w[en th].each { |loc| File.write(root.join("engines/billing/config/locales/#{loc}.yml"), "#{loc}:\n  billing: {}\n") }

      generator_class.start([ "billing", "widgets", "--actions=new" ], destination_root: dir)
      controller = root.join("engines/billing/app/controllers/rafelo/billing/widgets_controller.rb").read
      expect(controller).to include("route(:billing, :new_widget)")
      expect(controller).not_to include("route(:billing, :widgets)")
      expect(root.join("engines/billing/spec/requests/widgets_spec.rb").read).to include(
        'redirect_to("/#{locale}/billing/widgets/new")'
      )

      FileUtils.rm_rf(root.join("engines/billing"))
      FileUtils.mkdir_p(root.join("engines/billing/config/locales"))
      FileUtils.mkdir_p(root.join("engines/billing/config/contracts"))
      File.write(root.join("engines/billing/config/routes.rb"), "Rafelo::Billing::Engine.routes.draw do\nend\n")
      File.write(root.join("engines/billing/config/permissions.yml"), "--- {}\n")
      %w[en th].each { |loc| File.write(root.join("engines/billing/config/locales/#{loc}.yml"), "#{loc}:\n  billing: {}\n") }

      generator_class.start([ "billing", "widgets", "--actions=edit" ], destination_root: dir)
      controller = root.join("engines/billing/app/controllers/rafelo/billing/widgets_controller.rb").read
      expect(controller).to include("route(:billing, :edit_widget, id: params[:id])")
      expect(controller).not_to include("route(:billing, :widget, id: params[:id])")
      expect(root.join("engines/billing/spec/requests/widgets_spec.rb").read).to include(
        'redirect_to("/#{locale}/billing/widgets/1/edit")'
      )
    end
  end

  it "defines the form route when create or update is requested directly" do
    { "create" => "new", "update" => "edit" }.each do |action, form_action|
      Dir.mktmpdir do |dir|
        root = Pathname(dir)
        FileUtils.mkdir_p(root.join("engines/billing/config/locales"))
        FileUtils.mkdir_p(root.join("engines/billing/config/contracts"))
        File.write(root.join("engines/billing/config/routes.rb"), "Rafelo::Billing::Engine.routes.draw do\nend\n")
        File.write(root.join("engines/billing/config/permissions.yml"), "--- {}\n")
        %w[en th].each { |loc| File.write(root.join("engines/billing/config/locales/#{loc}.yml"), "#{loc}:\n  billing: {}\n") }

        generator_class.start([ "billing", "widgets", "--actions=#{action}" ], destination_root: dir)

        routes = File.read(root.join("engines/billing/config/routes.rb"))
        expect(routes).to match(/\b#{action}\b/)
        expect(routes).to match(/\b#{form_action}\b/)
        request_spec = root.join("engines/billing/spec/requests/widgets_spec.rb").read
        expect(request_spec).to include("renders the #{form_action} page contract")
      end
    end
  end

  it "declares only the first page's resource in an empty manifest" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/billing/config/locales"))
      FileUtils.mkdir_p(root.join("engines/billing/config/contracts"))
      File.write(root.join("engines/billing/config/routes.rb"), "Rafelo::Billing::Engine.routes.draw do\nend\n")
      File.write(root.join("engines/billing/config/permissions.yml"), "billing: {}\n")
      %w[en th].each { |loc| File.write(root.join("engines/billing/config/locales/#{loc}.yml"), "#{loc}:\n  billing: {}\n") }

      generator_class.start([ "billing", "invoices", "--actions=index" ], destination_root: dir)

      permissions = YAML.safe_load_file(root.join("engines/billing/config/permissions.yml"))
      expect(permissions).to eq("billing" => { "invoice" => [ "read" ] })
    end
  end

  it "generates a complete default index-only slice with edit copy, hrefs in the item type and no unused bindings" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/billing/config/locales"))
      FileUtils.mkdir_p(root.join("engines/billing/config/contracts"))
      File.write(root.join("engines/billing/config/routes.rb"), "Rafelo::Billing::Engine.routes.draw do\nend\n")
      File.write(root.join("engines/billing/config/permissions.yml"), "billing: {}\n")
      %w[en th].each { |loc| File.write(root.join("engines/billing/config/locales/#{loc}.yml"), "#{loc}:\n  billing: {}\n") }

      generator_class.start([ "billing", "invoices" ], destination_root: dir)

      locale = YAML.safe_load_file(root.join("engines/billing/config/locales/en.yml"))
      expect(locale.dig("en", "billing", "invoices", "edit")).to eq("Edit Invoice")
      types = root.join("engines/billing/app/frontend/pages/invoices/types.ts").read
      expect(types).to include('import type { Href } from "@design_system/safe_url";')
      expect(types).to include("showHref: Href | null;")
      expect(types).to include("editHref: Href | null;")
      container = root.join("engines/billing/app/frontend/containers/invoices/index_container.tsx").read
      expect(container).not_to include('import { Link } from "@design_system/link";')
      expect(container).not_to match(/^\s+newHref,$/m)
      expect(container).not_to match(/^\s+can,$/m)
      expect(container).to include('editLabel={t("invoices.edit")}')
      props = root.join("engines/billing/app/props/rafelo/billing/invoices_index_props.rb").read
      expect(props).to include("can: {}")
      expect(props).not_to include("capability")
    end
  end

  it "gates the index edit link on the update capability and lists it in the page schema" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/billing/config/locales"))
      FileUtils.mkdir_p(root.join("engines/billing/config/contracts"))
      File.write(root.join("engines/billing/config/routes.rb"), "Rafelo::Billing::Engine.routes.draw do\nend\n")
      File.write(root.join("engines/billing/config/permissions.yml"), "billing: {}\n")
      %w[en th].each { |loc| File.write(root.join("engines/billing/config/locales/#{loc}.yml"), "#{loc}:\n  billing: {}\n") }

      generator_class.start([ "billing", "invoices", "--actions=index,edit" ], destination_root: dir)

      props = root.join("engines/billing/app/props/rafelo/billing/invoices_index_props.rb").read
      expect(props).to include("INVOICE_UPDATE, :update?")
      expect(props).to include("can: capabilities(Rafelo::Billing::Permissions::INVOICE_UPDATE)")
      schema = root.join("engines/billing/app/frontend/pages/invoices/index.schema.ts").read
      expect(schema).to include('can: ["invoice.update"] as const')
      container = root.join("engines/billing/app/frontend/containers/invoices/index_container.tsx").read
      expect(container).to include('const canEdit = can["invoice.update"]?.allowed ?? false;')
      expect(container).to include("editHref: canEdit ? item.editHref : null")
    end
  end

  it "generates a show slice without an unused can binding and a new-only gateway without a trailing blank line" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/billing/config/locales"))
      FileUtils.mkdir_p(root.join("engines/billing/config/contracts"))
      File.write(root.join("engines/billing/config/routes.rb"), "Rafelo::Billing::Engine.routes.draw do\nend\n")
      File.write(root.join("engines/billing/config/permissions.yml"), "billing: {}\n")
      %w[en th].each { |loc| File.write(root.join("engines/billing/config/locales/#{loc}.yml"), "#{loc}:\n  billing: {}\n") }

      generator_class.start([ "billing", "invoices", "--actions=index,show,new,edit" ], destination_root: dir)
      show = root.join("engines/billing/app/frontend/containers/invoices/show_container.tsx").read
      expect(show).to include("InvoiceShowContainer({ invoice, indexHref }: Props)")
      expect(show).not_to include(", can }")
    end

    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/billing/config/locales"))
      FileUtils.mkdir_p(root.join("engines/billing/config/contracts"))
      File.write(root.join("engines/billing/config/routes.rb"), "Rafelo::Billing::Engine.routes.draw do\nend\n")
      File.write(root.join("engines/billing/config/permissions.yml"), "billing: {}\n")
      %w[en th].each { |loc| File.write(root.join("engines/billing/config/locales/#{loc}.yml"), "#{loc}:\n  billing: {}\n") }

      generator_class.start([ "billing", "invoices", "--actions=new" ], destination_root: dir)
      gateway = root.join("engines/billing/app/gateways/rafelo/billing/invoices_gateway.rb").read
      expect(gateway).not_to include("\n\n  end\nend\n")
      expect(gateway).to include("def create(payload:, idempotency_key:)")
    end
  end

  it "adds a page's actions to the singular manifest resource" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/billing/config/locales"))
      FileUtils.mkdir_p(root.join("engines/billing/config/contracts"))
      File.write(root.join("engines/billing/config/routes.rb"), "Rafelo::Billing::Engine.routes.draw do\nend\n")
      File.write(root.join("engines/billing/config/permissions.yml"), "billing:\n  invoice: [read, create]\n")
      %w[en th].each { |loc| File.write(root.join("engines/billing/config/locales/#{loc}.yml"), "#{loc}:\n  billing: {}\n") }

      generator_class.start([ "billing", "invoices", "--actions=index" ], destination_root: dir)

      permissions = YAML.safe_load_file(root.join("engines/billing/config/permissions.yml"))
      expect(permissions.dig("billing", "invoice")).to eq([ "read", "create" ])
      expect(permissions.dig("billing", "invoices")).to be_nil

      policy = root.join("engines/billing/app/policies/rafelo/billing/invoice_policy.rb").read
      expect(policy).to include("INVOICE_READ")
      expect(policy).not_to include("INVOICES_READ")
      expect(root.join("engines/billing/spec/requests/invoices_spec.rb").read)
        .to include('"billing:invoice:read"')
    end
  end

  it "keeps the stable permission prefix and registry path after a rename" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/invoicing/config/locales"))
      FileUtils.mkdir_p(root.join("engines/invoicing/config/contracts"))
      File.write(root.join("engines/invoicing/config/module.rb"), <<~RUBY)
        Rafelo::Core::Modules.register(
          key: :invoicing,
          engine: Rafelo::Invoicing::Engine,
          path: "/billing",
          permission_prefixes: [ "billing" ],
          nav: { order: 10, label_key: "invoicing.nav.title", icon: "folder" }
        )
      RUBY
      File.write(root.join("engines/invoicing/config/permissions.yml"), "billing:\n  invoices:\n    - read\n")
      File.write(root.join("engines/invoicing/config/routes.rb"), "Rafelo::Invoicing::Engine.routes.draw do\nend\n")
      %w[en th].each { |loc| File.write(root.join("engines/invoicing/config/locales/#{loc}.yml"), "#{loc}:\n  invoicing: {}\n") }

      generator_class.start([ "invoicing", "widgets", "--actions=index,new,edit" ], destination_root: dir)

      permissions = YAML.safe_load_file(root.join("engines/invoicing/config/permissions.yml"))
      expect(permissions).to have_key("billing")
      expect(permissions).not_to have_key("invoicing")
      expect(permissions.dig("billing", "widget")).to eq([ "read", "create", "update" ])

      request_spec = root.join("engines/invoicing/spec/requests/widgets_spec.rb").read
      expect(request_spec).to include("/\#{locale}/billing/widgets")
      expect(request_spec).to include('"billing:widget:read"')
      expect(request_spec).not_to include("/\#{locale}/invoicing/widgets")
      expect(root.join("engines/invoicing/app/controllers/rafelo/invoicing/widgets_controller.rb").read).to include(
        "route(:invoicing"
      )
    end
  end

  it "generates an edit/update slice with props, frontend files, and request specs" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/billing/config/locales"))
      FileUtils.mkdir_p(root.join("engines/billing/config/contracts"))
      File.write(root.join("engines/billing/config/routes.rb"), "Rafelo::Billing::Engine.routes.draw do\nend\n")
      File.write(root.join("engines/billing/config/permissions.yml"), "--- {}\n")
      %w[en th].each { |loc| File.write(root.join("engines/billing/config/locales/#{loc}.yml"), "#{loc}:\n  billing: {}\n") }

      generator_class.start([ "billing", "widgets", "--actions=edit" ], destination_root: dir)

      controller = root.join("engines/billing/app/controllers/rafelo/billing/widgets_controller.rb").read
      expect(controller).to include("def edit")
      expect(controller).to include("def update")
      expect(controller).not_to include("def index")
      expect(root.join("engines/billing/app/props/rafelo/billing/widgets_edit_props.rb")).to exist
      expect(root.join("engines/billing/app/props/rafelo/billing/widgets_index_props.rb")).not_to exist
      expect(root.join("engines/billing/app/frontend/pages/widgets/edit.tsx")).to exist
      expect(root.join("engines/billing/app/frontend/pages/widgets/edit.schema.ts")).to exist
      expect(root.join("engines/billing/app/frontend/screens/widgets/edit_screen.tsx")).to exist
      expect(root.join("engines/billing/app/frontend/pages/widgets/index.tsx")).not_to exist
      request_spec = root.join("engines/billing/spec/requests/widgets_spec.rb").read
      expect(request_spec).to include('renders the edit page contract')
      expect(request_spec).to include('match_page_schema("billing/widgets/edit")')
      expect(request_spec).to include('redirects back with errors when update params are invalid')
      expect(request_spec).not_to include('renders the index page contract')

      en_locale = YAML.safe_load(root.join("engines/billing/config/locales/en.yml").read)
      th_locale = YAML.safe_load(root.join("engines/billing/config/locales/th.yml").read)
      expect(en_locale.dig("en", "billing", "widgets", "title")).to eq("Widgets")
      expect(en_locale.dig("en", "billing", "widgets", "edit")).to eq("Edit Widget")
      expect(th_locale.dig("th", "billing", "widgets", "title")).to eq("[th] Widgets")
      expect(th_locale.dig("th", "billing", "widgets", "edit")).to eq("[th] Edit Widget")
    end
  end

  it "selects the requested upstream and refuses an unknown one" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/billing/config/locales"))
      FileUtils.mkdir_p(root.join("engines/billing/config/contracts"))
      File.write(root.join("engines/billing/config/routes.rb"), "Rafelo::Billing::Engine.routes.draw do\nend\n")
      File.write(root.join("engines/billing/config/permissions.yml"), "--- {}\n")
      %w[en th].each { |loc| File.write(root.join("engines/billing/config/locales/#{loc}.yml"), "#{loc}:\n  billing: {}\n") }
      allow(Rails.application.config.x).to receive(:upstreams).and_return({ api: Object.new, crm: Object.new })

      generator_class.start([ "billing", "widgets", "--actions=index", "--upstream=crm" ], destination_root: dir)

      gateway = root.join("engines/billing/app/gateways/rafelo/billing/widgets_gateway.rb").read
      expect(gateway).to include("upstream :crm")
      expect(root.join("engines/billing/spec/requests/widgets_spec.rb").read).to include("fetch(:crm)")
    end
  end

  it "refuses an upstream the app does not configure" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/billing/config"))
      File.write(root.join("engines/billing/config/routes.rb"), "Rafelo::Billing::Engine.routes.draw do\nend\n")
      allow(Rails.application.config.x).to receive(:upstreams).and_return({ api: Object.new })

      expect {
        begin
          generator_class.start([ "billing", "widgets", "--upstream=crm" ], destination_root: dir)
        rescue SystemExit, Thor::Error
          nil
        end
      }.not_to raise_error
      expect(root.join("engines/billing/app/gateways")).not_to exist
    end
  end

  it "generates copy, design-system controls, layers, and allow-listed props" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/billing/config/locales"))
      FileUtils.mkdir_p(root.join("engines/billing/config/contracts"))
      File.write(root.join("engines/billing/config/routes.rb"), "Rafelo::Billing::Engine.routes.draw do\nend\n")
      File.write(root.join("engines/billing/config/permissions.yml"), "--- {}\n")
      %w[en th].each { |loc| File.write(root.join("engines/billing/config/locales/#{loc}.yml"), "#{loc}:\n  billing: {}\n") }

      generator_class.start([ "billing", "widgets", "--actions=index,show,new,edit" ], destination_root: dir)

      frontend = Dir[root.join("engines/billing/app/frontend/**/*.{ts,tsx}")].to_h { |path| [ path, File.read(path) ] }
      frontend.each do |path, body|
        expect(body).not_to match(/<(button|input|select|textarea|a)(\s|>)/), "#{path} renders a raw control (FE-07)"
      end

      page = root.join("engines/billing/app/frontend/pages/widgets/index.tsx").read
      expect(page).to include("useBillingTranslation")
      expect(page).to include('t("widgets.title")')
      expect(page).not_to include("useForm")

      screen = root.join("engines/billing/app/frontend/screens/widgets/index_screen.tsx").read
      expect(screen).to include("WidgetsIndexContainer")

      container = root.join("engines/billing/app/frontend/containers/widgets/index_container.tsx").read
      expect(container).to include("useBillingTranslation")
      expect(container).to include("Link")
      expect(container).not_to include("useForm")
      expect(container).to include('"@design_system/link"')
      expect(container).to include('"@design_system/pagination"')
      expect(container).not_to include('"@design_system/public"')

      new_container = root.join("engines/billing/app/frontend/containers/widgets/new_container.tsx").read
      expect(new_container).to include("useForm")
      expect(new_container).to include('t("widgets.create")')

      form_component = root.join("engines/billing/app/frontend/components/widgets/form.tsx").read
      expect(form_component).to include("TextField")
      expect(form_component).to include('t("widgets.name")')
      expect(form_component).to include('"@design_system/text_field"')
      expect(form_component).not_to include('"@design_system/public"')

      props = root.join("engines/billing/app/props/rafelo/billing/widgets_index_props.rb").read
      expect(props).to include("row.id.to_s")
      expect(props).not_to include("@items = items")

      %w[en th].each do |locale|
        copy = YAML.safe_load(root.join("engines/billing/config/locales/#{locale}.yml").read)
        expect(copy.dig(locale, "billing", "widgets").keys).to include(
          "title", "new", "edit", "empty", "id", "name", "create", "save", "created", "updated", "back",
          "pagination", "previous", "next"
        )
        expect(copy.dig(locale, "billing", "widgets", "created")).to eq(locale == "en" ? "Created." : "[th] Created.")
        expect(copy.dig(locale, "billing", "widgets", "updated")).to eq(locale == "en" ? "Updated." : "[th] Updated.")
      end
    end
  end

  it "generates the write gateway, form, 303 behavior and request-spec evidence" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir)
      FileUtils.mkdir_p(root.join("engines/billing/config/locales"))
      FileUtils.mkdir_p(root.join("engines/billing/config/contracts"))
      File.write(root.join("engines/billing/config/routes.rb"), "Rafelo::Billing::Engine.routes.draw do\nend\n")
      File.write(root.join("engines/billing/config/permissions.yml"), "--- {}\n")
      %w[en th].each { |loc| File.write(root.join("engines/billing/config/locales/#{loc}.yml"), "#{loc}:\n  billing: {}\n") }

      generator_class.start([ "billing", "widgets", "--actions=index,new,edit" ], destination_root: dir)

      gateway = root.join("engines/billing/app/gateways/rafelo/billing/widgets_gateway.rb").read
      expect(gateway).to include("def find(id:)")
      expect(gateway).to include('client.get("widgets/#{ERB::Util.url_encode(id)}")')
      expect(gateway).to include("Page.new(items: items, total: total.to_i)")
      expect(gateway).to include("def create(payload:, idempotency_key:)")
      expect(gateway).to include("def update(id:, payload:, idempotency_key:, if_match:)")
      expect(gateway).to include('client.post("widgets"')
      expect(gateway).to include('client.patch("widgets/#{ERB::Util.url_encode(id)}"')
      expect(gateway).to include("if_match: if_match")

      form = root.join("engines/billing/app/forms/rafelo/billing/widget_form.rb").read
      expect(form).to include("< Rafelo::Core::Form")
      expect(form).to include("validates :name, presence: true")
      expect(form).to include("attribute :version, :string")

      controller = root.join("engines/billing/app/controllers/rafelo/billing/widgets_controller.rb").read
      expect(controller).to include("IdempotencyClaim.call")
      expect(controller).to include("gateway(Rafelo::Billing::WidgetsGateway).create")
      expect(controller).to include("gateway(Rafelo::Billing::WidgetsGateway).update")
      expect(controller).to include("Rafelo::Core::ValidationFailed")
      expect(controller).to include("resource.conflict")
      expect(controller).to include('notice: t("billing.widgets.created")')
      expect(controller).to include('notice: t("billing.widgets.updated")')

      index_schema = root.join("engines/billing/app/frontend/pages/widgets/index.schema.ts").read
      expect(index_schema).to include('can: ["widget.create", "widget.update"] as const')
      expect(index_schema).not_to include("billing:widgets:create")
      expect(index_schema).not_to include("paginated: false")
      index_props = root.join("engines/billing/app/props/rafelo/billing/widgets_index_props.rb").read
      expect(index_props).to include("perPage: @query.per_page")
      expect(index_props).to include("@total = total.to_i")
      fixture = JSON.parse(root.join("engines/billing/spec/fixtures/upstream/api/widgets/index.json").read)
      expect(fixture.fetch("items").length).to eq(Rafelo::Core::ListQuery.max_per_page)
      expect(fixture.dig("pagination", "total")).to be > Rafelo::Core::ListQuery.max_per_page
      expect(root.join("engines/billing/spec/fixtures/upstream/api/widgets/show.json")).to exist
      index_container = root.join("engines/billing/app/frontend/containers/widgets/index_container.tsx").read
      expect(index_container).to include('can["widget.create"]?.allowed')

      request_spec = root.join("engines/billing/spec/requests/widgets_spec.rb").read
      expect(request_spec).to include("renders the index page contract at the maximum page size")
      expect(request_spec).to include("Rails.application.config.x.upstreams.fetch(:api).base_url")
      expect(request_spec).not_to include("/en/")
      expect(request_spec).not_to include("localhost:4000")
      expect(request_spec).to include('version: record.fetch("version")')
      expect(root.join("engines/billing/app/frontend/components/widgets/list.test.tsx")).to exist
      expect(root.join("engines/billing/app/frontend/components/widgets/form.test.tsx")).to exist
      expect(request_spec).to include("creates through the gateway, redirects with 303, and replays without a second call")
      expect(request_spec).to include("upstream rejects the create")
      expect(request_spec).to include("updates through the gateway")
      expect(request_spec).to include("upstream rejects the update")
      expect(request_spec).to include("a_request(:post")
      expect(request_spec).to include('flash[:notice]).to eq(I18n.t("billing.widgets.created"))')
      expect(request_spec).to include('flash[:notice]).to eq(I18n.t("billing.widgets.updated"))')

      new_container = root.join("engines/billing/app/frontend/containers/widgets/new_container.tsx").read
      expect(new_container).to include("focusFirstError")
      expect(new_container).to include("ref={formRef}")
      expect(new_container).to include("baseError={formErrors.base}")
      expect(new_container).to include('"@design_system/button"')
      expect(new_container).to include('"@design_system/focus_first_error"')
      expect(new_container).not_to include('"@design_system/public"')
      expect(new_container).to include("useUiState")
      expect(new_container).to include("useEffect")
      expect(new_container).to include('if (errorSignature !== "{}") focusFirstError')
      new_container_test = root.join("engines/billing/app/frontend/containers/widgets/new_container.test.tsx").read
      expect(new_container_test).to include("server 303 renders errors")
      expect(new_container_test).not_to include("options.onError()")

      edit_container = root.join("engines/billing/app/frontend/containers/widgets/edit_container.tsx").read
      expect(edit_container).to include("focusFirstError")
      expect(edit_container).to include("baseError={formErrors.base}")
      expect(edit_container).to include("useUiState")
      expect(edit_container).to include("useEffect")
      edit_container_test = root.join("engines/billing/app/frontend/containers/widgets/edit_container.test.tsx").read
      expect(edit_container_test).to include("server 303 renders errors")
      expect(edit_container_test).not_to include("options.onError()")

      form_component = root.join("engines/billing/app/frontend/components/widgets/form.tsx").read
      expect(form_component).to include("data-error-summary")
      expect(root.join("engines/billing/app/frontend/components/widgets/form.test.tsx").read).to include(
        "form.base-error",
      )
    end
  end
end
