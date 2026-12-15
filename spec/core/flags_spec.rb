require "rails_helper"

RSpec.describe Rafelo::Core::Flags do
  it "loads flags once and answers a missing flag as off" do
    flags = described_class.load("billing" => true, "search" => false)

    expect(flags[:billing]).to be(true)
    expect(flags[:search]).to be(false)
    expect(flags[:missing]).to be_nil
  end

  it "reads the configured flags" do
    expect(described_class.current).to include(billing: false)
    expect(described_class.enabled?(:billing)).to be(false)
  end

  it "turns on only module registry flags in the browser smoke server (EP7)" do
    original_smoke = Rails.application.config.x.e2e_smoke
    original_flags = Rails.application.config.x.flags
    entry = Rafelo::Core::Modules::Entry.new(
      key: :smoke, engine: Object.new, path: "/smoke", permission_prefixes: [],
      legacy_paths: {}, nav: {}, flag: :billing
    )
    allow(Rafelo::Core::Modules).to receive(:all).and_return([ entry ])
    Rails.application.config.x.e2e_smoke = true
    Rails.application.config.x.flags = original_flags.merge(billing: false, search: false)

    expect(described_class.enabled?(:billing)).to be(true)
    expect(described_class.enabled?(:search)).to be(false)
  ensure
    Rails.application.config.x.e2e_smoke = original_smoke
    Rails.application.config.x.flags = original_flags
  end
end
