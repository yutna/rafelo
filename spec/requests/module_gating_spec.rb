require "rails_helper"

require Rails.root.join("engines/core/spec/dummy_engine/lib/dummy_engine")

RSpec.describe "Module gating", type: :request do
  def dark_entry(flag: :dummy_flag)
    Rafelo::Core::Modules::Entry.new(
      key: :dummy,
      engine: DummyEngine::Engine,
      path: "/dummy",
      permission_prefixes: [ "dummy" ],
      legacy_paths: {},
      nav: {},
      flag: flag
    )
  end

  def other_entry(flag:)
    engine = Struct.new(:railtie_namespace).new(Module.new)
    Rafelo::Core::Modules::Entry.new(
      key: :other,
      engine: engine,
      path: "/dummy/orders",
      permission_prefixes: [ "other" ],
      legacy_paths: {},
      nav: {},
      flag: flag
    )
  end

  def plain_entry(flag: :dummy_flag)
    engine = Struct.new(:railtie_namespace, :root).new(nil, DummyEngine::Engine.root)
    Rafelo::Core::Modules::Entry.new(
      key: :plain,
      engine: engine,
      path: "/dummy",
      permission_prefixes: [ "plain" ],
      legacy_paths: {},
      nav: {},
      flag: flag
    )
  end

  def ancestor_root_entry(flag:)
    engine = Struct.new(:railtie_namespace, :root).new(nil, Rails.root)
    Rafelo::Core::Modules::Entry.new(
      key: :legacy,
      engine: engine,
      path: "/legacy",
      permission_prefixes: [ "legacy" ],
      legacy_paths: {},
      nav: {},
      flag: flag
    )
  end

  before do
    allow(Rafelo::Core::Modules).to receive(:all).and_return([ dark_entry ])
    allow(Rafelo::Core::Flags).to receive(:enabled?).and_call_original
  end

  it "returns 404 for a dark module route inside a mounted engine" do
    allow(Rafelo::Core::Flags).to receive(:enabled?).with(:dummy_flag).and_return(false)

    get "/en/dummy/widgets"

    expect(response).to have_http_status(:not_found)
  end

  it "serves the route when the module flag is on" do
    allow(Rafelo::Core::Flags).to receive(:enabled?).with(:dummy_flag).and_return(true)

    get "/en/dummy/widgets", headers: auth_headers

    expect(response).to have_http_status(:ok)
  end

  it "checks the controller's engine when another module shares the first path segment" do
    allow(Rafelo::Core::Modules).to receive(:all).and_return([ other_entry(flag: nil), dark_entry(flag: :dummy_flag) ])
    allow(Rafelo::Core::Flags).to receive(:enabled?).with(:dummy_flag).and_return(false)

    get "/en/dummy/widgets"

    expect(response).to have_http_status(:not_found)
  end

  it "serves the controller's own module when another module sharing the segment is dark" do
    allow(Rafelo::Core::Modules).to receive(:all).and_return([ other_entry(flag: :other_flag), dark_entry(flag: nil) ])
    allow(Rafelo::Core::Flags).to receive(:enabled?).with(:other_flag).and_return(false)

    get "/en/dummy/widgets", headers: auth_headers

    expect(response).to have_http_status(:ok)
  end

  it "gates a non-isolated flagged engine by its controller file" do
    allow(Rafelo::Core::Modules).to receive(:all).and_return([ plain_entry(flag: :dummy_flag) ])
    allow(Rafelo::Core::Flags).to receive(:enabled?).with(:dummy_flag).and_return(false)

    get "/en/dummy/widgets"

    expect(response).to have_http_status(:not_found)
  end

  it "serves a non-isolated flagged engine when its flag is on" do
    allow(Rafelo::Core::Modules).to receive(:all).and_return([ plain_entry(flag: :dummy_flag) ])
    allow(Rafelo::Core::Flags).to receive(:enabled?).with(:dummy_flag).and_return(true)

    get "/en/dummy/widgets", headers: auth_headers

    expect(response).to have_http_status(:ok)
  end

  it "keeps a dark module gated when a non-isolated ancestor root entry is registered first" do
    allow(Rafelo::Core::Modules).to receive(:all).and_return(
      [ ancestor_root_entry(flag: nil), dark_entry(flag: :dummy_flag) ]
    )
    allow(Rafelo::Core::Flags).to receive(:enabled?).with(:dummy_flag).and_return(false)

    get "/en/dummy/widgets"

    expect(response).to have_http_status(:not_found)
  end

  it "keeps a dark module gated when a non-isolated ancestor root entry is registered last" do
    allow(Rafelo::Core::Modules).to receive(:all).and_return(
      [ dark_entry(flag: :dummy_flag), ancestor_root_entry(flag: nil) ]
    )
    allow(Rafelo::Core::Flags).to receive(:enabled?).with(:dummy_flag).and_return(false)

    get "/en/dummy/widgets"

    expect(response).to have_http_status(:not_found)
  end

  it "does not gate host controllers with a non-isolated ancestor root entry's flag" do
    allow(Rafelo::Core::Modules).to receive(:all).and_return([ ancestor_root_entry(flag: :legacy_flag) ])
    allow(Rafelo::Core::Flags).to receive(:enabled?).with(:legacy_flag).and_return(false)

    get "/en/sign_in"

    expect(response).to have_http_status(:ok)
  end
end
