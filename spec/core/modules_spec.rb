require "rails_helper"

RSpec.describe Rafelo::Core::Modules do
  before(:context) { @boot_keys = described_class.all.map(&:key) }

  # Simulates an adopter boot module keyed like a fixture (for example
  # :billing) so the isolation canary can prove the example registry never
  # meets it. The boot entries are restored after the example.
  around(:each, :adopter_boot_key) do |example|
    Rails.application.routes.routes
    boot_before = described_class.instance_variable_get(:@boot_entries) || described_class.all
    key = example.metadata[:adopter_boot_key]
    engine = Struct.new(:railtie_namespace).new(nil)
    seeded = described_class.register(key: key, engine: engine, path: "/#{key}")
    described_class.instance_variable_set(:@boot_entries, [ *boot_before, seeded ])
    described_class.reset!
    @adopter_boot_seeded = described_class.all.map(&:key).include?(key)
    example.run
  ensure
    described_class.instance_variable_set(:@boot_entries, boot_before)
    described_class.reset!
  end

  # Every example that registers fixture modules runs on an empty registry so
  # an adopter's own module (billing, ledger, payments, reports, ...) never
  # collides with a fixture. Boot entries are restored after the example (#2417).
  around(:each, :empty_registry) do |example|
    boot_before = described_class.instance_variable_get(:@boot_entries)
    entries_before = described_class.all
    original_boot = boot_before || entries_before
    Rails.application.routes.routes
    original_boot = described_class.instance_variable_get(:@boot_entries) || original_boot
    described_class.instance_variable_set(:@boot_entries, [])
    described_class.reset!
    example.run
  ensure
    described_class.instance_variable_set(:@boot_entries, original_boot) if original_boot
    described_class.reset!
    expected = Array(original_boot).map(&:key)
    unless described_class.instance_variable_get(:@boot_entries) == original_boot &&
           described_class.all.map(&:key) == expected
      raise "module registry boot entries were not restored after the example"
    end
  end

  before { Rails.application.routes.routes }
  after { described_class.reset! }

  def stub_routes(app_route: nil, mounted: {})
    extra = ActionDispatch::Routing::RouteSet.new
    extra.draw do
      get app_route, to: ->(_env) { [ 200, {}, [ "ok" ] ] } if app_route
      mounted.each { |name, engine| mount engine => "/#{name}", as: name }
    end
    allow(Rails.application.routes).to receive(:routes).and_return(Rails.application.routes.routes.to_a + extra.routes.to_a)
  end

  # FE-17: the registry entry is the source of the icon name, and the icon map
  # is the set of names the frontend component can render. `api:generate` writes
  # it from the TypeScript union through the compiler's parser, so a quoted or
  # nested key in icon.tsx cannot change the answer (FE-17, TS-07).
  def icon_map
    JSON.parse(Rails.root.join("engines/design_system/config/icon_names.json").read).fetch("names")
  end

  def unknown_module_icons
    described_class.all.filter_map { |entry| entry.nav[:icon] } - icon_map
  end

  it "registers a module with defaults", :empty_registry do
    entry = described_class.register(key: :ledger, engine: ->(_env) { [ 200, {}, [ "ok" ] ] })

    expect(entry.path).to eq("/ledger")
    expect(entry.permission_prefixes).to eq([ "ledger" ])
    expect(described_class.fetch(:ledger)).to eq(entry)
  end

  it "rejects a duplicate key", :empty_registry do
    described_class.register(key: :ledger, engine: ->(_env) { [ 200, {}, [ "ok" ] ] })
    described_class.register(key: :ledger, engine: ->(_env) { [ 200, {}, [ "ok" ] ] }, path: "/other")

    expect { described_class.validate! }.to raise_error(ArgumentError, /duplicate module key/)
  end

  it "rejects a duplicate path", :empty_registry do
    described_class.register(key: :ledger, engine: ->(_env) { [ 200, {}, [ "ok" ] ] })
    described_class.register(key: :payments, engine: ->(_env) { [ 200, {}, [ "ok" ] ] }, path: "/ledger")

    expect { described_class.validate! }.to raise_error(ArgumentError, /duplicate module path/)
  end

  it "rejects a reserved key or first path segment", :empty_registry do
    expect { described_class.register(key: :core, engine: ->(_env) { [ 200, {}, [ "ok" ] ] }) }.to raise_error(ArgumentError, /reserved/)
    expect { described_class.register(key: :auth, engine: ->(_env) { [ 200, {}, [ "ok" ] ] }) }.to raise_error(ArgumentError, /reserved/)
    expect { described_class.register(key: :safe, engine: ->(_env) { [ 200, {}, [ "ok" ] ] }, path: "/core/extra") }.to raise_error(ArgumentError, /reserved/)
    expect { described_class.register(key: :safe, engine: ->(_env) { [ 200, {}, [ "ok" ] ] }, path: "/sign_in/extra") }.to raise_error(ArgumentError, /reserved/)
    expect { described_class.register(key: :safe, engine: ->(_env) { [ 200, {}, [ "ok" ] ] }, path: "/up/extra") }.to raise_error(ArgumentError, /reserved/)
  end

  it "rejects a locale-shaped key or path", :empty_registry do
    expect { described_class.register(key: :en, engine: ->(_env) { [ 200, {}, [ "ok" ] ] }) }.to raise_error(ArgumentError, /reserved/)
    expect { described_class.register(key: :safe, engine: ->(_env) { [ 200, {}, [ "ok" ] ] }, path: "/th") }.to raise_error(ArgumentError, /reserved/)
  end

  it "rejects a key or first segment added by the app routes", :empty_registry do
    engine = ->(_env) { [ 200, {}, [ "ok" ] ] }
    described_class.register(key: :reports, engine: engine)
    stub_routes(app_route: "reports")

    expect { described_class.validate_routes! }.to raise_error(ArgumentError, /key is reserved: reports/)
  end

  it "rejects a first path segment added by the app routes", :empty_registry do
    engine = ->(_env) { [ 200, {}, [ "ok" ] ] }
    described_class.register(key: :safe, engine: engine, path: "/reports/extra")
    stub_routes(app_route: "reports")

    expect { described_class.validate_routes! }.to raise_error(ArgumentError, /path is reserved: reports/)
  end

  it "accepts a module the app mounts under its route name", :empty_registry do
    engine = ->(_env) { [ 200, {}, [ "ok" ] ] }
    described_class.register(key: :ledger, engine: engine)
    stub_routes(mounted: { ledger: engine })

    expect { described_class.validate_routes! }.not_to raise_error
  end

  it "raises when a registered module is not mounted in the app's routes", :empty_registry do
    engine = ->(_env) { [ 200, {}, [ "ok" ] ] }
    described_class.register(key: :ledger, engine: engine)
    stub_routes(app_route: "reports")

    expect { described_class.validate_routes! }
      .to raise_error(ArgumentError, /module ledger is not mounted/)
  end

  it "runs the reserved-route and mount checks from the after_routes_loaded hook", :empty_registry do
    engine = ->(_env) { [ 200, {}, [ "ok" ] ] }
    described_class.register(key: :ledger, engine: engine)
    stub_routes(app_route: "reports")

    expect { ActiveSupport.run_load_hooks(:after_routes_loaded, Rails.application) }
      .to raise_error(ArgumentError, /module ledger is not mounted/)
  end

  it "boots the real modules mounted in the app's routes" do
    expect(described_class.all.map(&:key)).to eq(@boot_keys)
    expect { described_class.validate_routes! }.not_to raise_error
  end

  it "rejects a duplicate navigation order", :empty_registry do
    described_class.register(key: :ledger, engine: ->(_env) { [ 200, {}, [ "ok" ] ] }, nav: { order: 10 })
    described_class.register(key: :payments, engine: ->(_env) { [ 200, {}, [ "ok" ] ] }, path: "/payments", nav: { order: 10 })

    expect { described_class.validate! }.to raise_error(ArgumentError, /navigation order/)
  end

  it "knows when an engine has a root route", :empty_registry do
    with_root = Class.new do
      def self.routes = Struct.new(:routes).new([ Struct.new(:name).new("root") ])
    end
    without_root = Class.new do
      def self.routes = Struct.new(:routes).new([])
    end

    fake_route = Struct.new(:name, :path).new("ledger", Struct.new(:spec).new("/:locale/ledger(.:format)"))
    expect(described_class.register(key: :ledger, engine: with_root).root_route?).to be(true)
    expect(described_class.register(key: :payments, engine: without_root, path: "/payments").root_route?).to be(false)
  end

  it "rejects a permission key two modules both declare", :empty_registry do
    Dir.mktmpdir("rafelo-module-a-") do |first|
      Dir.mktmpdir("rafelo-module-b-") do |second|
        [ first, second ].each do |root|
          FileUtils.mkdir_p(File.join(root, "config"))
          File.write(File.join(root, "config", "permissions.yml"), "billing:\n  invoice: [read]\n")
        end
        first_engine = Struct.new(:root).new(Pathname.new(first))
        second_engine = Struct.new(:root).new(Pathname.new(second))

        described_class.register(key: :ledger, engine: first_engine)
        described_class.register(key: :payments, engine: second_engine, path: "/payments")

        expect { described_class.validate! }.to raise_error(ArgumentError, /permission key billing:invoice:read/)
      end
    end
  end

  it "raises on a malformed permissions manifest while validating", :empty_registry do
    Dir.mktmpdir("rafelo-module-") do |root|
      FileUtils.mkdir_p(File.join(root, "config"))
      File.write(File.join(root, "config", "permissions.yml"), "billing:\n  invoice: read\n")
      engine = Struct.new(:root).new(Pathname.new(root))
      described_class.register(key: :ledger, engine: engine)

      expect { described_class.validate! }
        .to raise_error(Rafelo::Core::PermissionManifest::Invalid, /PM3/)
    end
  end

  it "maps every module icon to a design-system icon name" do
    expect(described_class.all.map(&:key)).to eq(@boot_keys)
    expect(icon_map).not_to be_empty
    expect(icon_map).to include("folder")
    expect(unknown_module_icons).to be_empty
  end

  it "sees an icon registered programmatically, not only a config file", :empty_registry do
    described_class.register(
      key: :ledger,
      engine: ->(_env) { [ 200, {}, [ "ok" ] ] },
      nav: { order: 30, label_key: "ledger.nav.title", icon: "unknown_icon" }
    )

    expect(unknown_module_icons).to contain_exactly("unknown_icon")
  end

  it "finds a module by its locale-prefixed first path segment", :empty_registry do
    entry = described_class.register(key: :ledger, engine: ->(_env) { [ 200, {}, [ "ok" ] ] })

    expect(described_class.for_path("/en/ledger/invoices/7?tab=1")).to eq(entry)
    expect(described_class.for_path("/th/ledger")).to eq(entry)
    expect(described_class.for_path("/ledger")).to eq(entry)
    expect(described_class.for_path("/en/other/ledger")).to be_nil
    expect(described_class.for_path("/en")).to be_nil
  end

  it "G1 finds the entry whose engine namespace is in the controller's module_parents", :empty_registry do
    acme = Module.new
    stub_const("GatingAcme", acme)
    controller = acme.const_set(:OrdersController, Class.new)
    engine = Struct.new(:railtie_namespace).new(acme)
    entry = described_class.register(key: :acme, engine: engine)

    expect(described_class.for_controller(controller)).to eq(entry)
  end

  it "G2 picks the innermost matching namespace regardless of registration order", :empty_registry do
    acme = Module.new
    stub_const("GatingAcme", acme)
    billing = Module.new
    acme.const_set(:Billing, billing)
    controller = billing.const_set(:InvoicesController, Class.new)
    outer_engine = Struct.new(:railtie_namespace).new(acme)
    inner_engine = Struct.new(:railtie_namespace).new(billing)

    described_class.register(key: :acme, engine: outer_engine)
    inner = described_class.register(key: :billing, engine: inner_engine, path: "/billing")
    expect(described_class.for_controller(controller)).to eq(inner)

    described_class.reset!
    described_class.register(key: :billing, engine: inner_engine, path: "/billing")
    inner = described_class.fetch(:billing)
    described_class.register(key: :acme, engine: outer_engine)
    expect(described_class.for_controller(controller)).to eq(inner)
  end

  it "G3 returns no entry when no namespace matches", :empty_registry do
    acme = Module.new
    stub_const("GatingAcme", acme)
    described_class.register(key: :acme, engine: Struct.new(:railtie_namespace).new(acme))
    unregistered = Module.new
    stub_const("GatingUnregistered", unregistered)
    unregistered_controller = unregistered.const_set(:ThingsController, Class.new)
    host_controller = stub_const("GatingHostController", Class.new)

    expect(described_class.for_controller(host_controller)).to be_nil
    expect(described_class.for_controller(Rafelo::Core::BaseController)).to be_nil
    expect(described_class.for_controller(unregistered_controller)).to be_nil
    expect(described_class.for_controller(Class.new)).to be_nil

    described_class.register(key: :plain, engine: Struct.new(:railtie_namespace).new(nil), path: "/plain")
    plain = Module.new
    stub_const("GatingPlain", plain)
    plain.const_set(:ThingsController, Class.new)
    expect(described_class.for_controller(GatingPlain::ThingsController)).to be_nil
  end

  it "G4 rejects a flagged entry whose engine does not call isolate_namespace", :empty_registry do
    plain_engine = Class.new do
      def self.railtie_namespace = nil
    end
    stub_const("GatingPlainEngine", plain_engine)
    described_class.register(key: :legacy, engine: plain_engine, path: "/legacy", flag: :legacy_beta)

    expect { described_class.validate! }.to raise_error(
      ArgumentError,
      "module legacy has a flag but its engine GatingPlainEngine does not call isolate_namespace; " \
      "a flagged module must be isolated (ARCH-06, BE-25)"
    )

    described_class.reset!
    described_class.register(key: :legacy, engine: plain_engine, path: "/legacy")
    expect { described_class.validate! }.not_to raise_error
  end

  it "keeps an adopter's boot entry with a fixture key out of the example", :empty_registry, adopter_boot_key: :billing do
    expect(@adopter_boot_seeded).to be(true)
    engine = Struct.new(:railtie_namespace).new(nil)
    fixture = described_class.register(key: :billing, engine: engine, path: "/billing")

    expect(described_class.fetch(:billing)).to eq(fixture)
    expect(described_class.all).to eq([ fixture ])
  end
end
