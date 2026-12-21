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

  def foreign_entry(flag:)
    engine = Struct.new(:railtie_namespace).new(Module.new)
    Rafelo::Core::Modules::Entry.new(
      key: :other,
      engine: engine,
      path: "/dummy",
      permission_prefixes: [ "other" ],
      legacy_paths: {},
      nav: {},
      flag: flag
    )
  end

  def root_entry(flag:, root: DummyEngine::Engine.root)
    engine = Struct.new(:railtie_namespace, :root).new(nil, root)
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

  before do
    allow(Rafelo::Core::Modules).to receive(:all).and_return([ dark_entry ])
    allow(Rafelo::Core::Flags).to receive(:enabled?).and_call_original
  end

  it "G5 finds the entry by namespace only, never by engine root, controller source file, or URL segment" do
    allow(Rafelo::Core::Modules).to receive(:all).and_return([ root_entry(flag: :dummy_flag) ])
    allow(Rafelo::Core::Flags).to receive(:enabled?).with(:dummy_flag).and_return(false)

    get "/en/dummy/widgets", headers: auth_headers

    expect(response).to have_http_status(:ok)

    allow(Rafelo::Core::Modules).to receive(:all).and_return([ foreign_entry(flag: :other_flag) ])
    allow(Rafelo::Core::Flags).to receive(:enabled?).with(:other_flag).and_return(false)

    get "/en/dummy/widgets", headers: auth_headers

    expect(response).to have_http_status(:ok)

    allow(Rafelo::Core::Modules).to receive(:all).and_return(
      [ foreign_entry(flag: nil), dark_entry(flag: :dummy_flag) ]
    )
    allow(Rafelo::Core::Flags).to receive(:enabled?).with(:dummy_flag).and_return(false)

    get "/en/dummy/widgets"

    expect(response).to have_http_status(:not_found)

    allow(Rafelo::Core::Modules).to receive(:all).and_return(
      [ foreign_entry(flag: :other_flag), dark_entry(flag: nil) ]
    )
    allow(Rafelo::Core::Flags).to receive(:enabled?).with(:other_flag).and_return(false)

    get "/en/dummy/widgets", headers: auth_headers

    expect(response).to have_http_status(:ok)

    allow(Rafelo::Core::Modules).to receive(:all).and_return(
      [ root_entry(flag: :legacy_flag, root: Rails.root) ]
    )
    allow(Rafelo::Core::Flags).to receive(:enabled?).with(:legacy_flag).and_return(false)

    get "/en/sign_in"

    expect(response).to have_http_status(:ok)
  end

  it "G6 evaluates the matched entry's flag for the viewer: off answers 404, on serves, no flag never gates" do
    allow(Rafelo::Core::Modules).to receive(:all).and_return([ dark_entry(flag: :dummy_flag) ])
    allow(Rafelo::Core::Flags).to receive(:enabled?).with(:dummy_flag).and_return(false)

    get "/en/dummy/widgets"

    expect(response).to have_http_status(:not_found)

    allow(Rafelo::Core::Flags).to receive(:enabled?).with(:dummy_flag).and_return(true)

    get "/en/dummy/widgets", headers: auth_headers

    expect(response).to have_http_status(:ok)

    allow(Rafelo::Core::Modules).to receive(:all).and_return([ dark_entry(flag: nil) ])

    get "/en/dummy/widgets", headers: auth_headers

    expect(response).to have_http_status(:ok)
  end
end
