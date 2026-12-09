require "rails_helper"

RSpec.describe Rafelo::Core::Locales do
  it "treats only a whole segment as a locale segment" do
    # The kernel spec ships to adopters, whose config/locales.yml may carry
    # another pattern; stub the default shape so the rule is what is tested.
    allow(described_class).to receive(:segment_pattern).and_return("[a-z]{2}")

    expect(described_class.locale_segment?("en")).to be(true)
    expect(described_class.locale_segment?("eng")).to be(false)
    expect(described_class.locale_segment?("enthusiast")).to be(false)
  end

  it "keeps the anchors when the configured pattern has a top-level alternation" do
    allow(described_class).to receive(:segment_pattern).and_return("[a-z]{2}|[a-z]{3}")

    expect(described_class.locale_segment?("eng")).to be(true)
    expect(described_class.locale_segment?("enthusiast")).to be(false)
    expect(described_class.route_constraint).to match("eng")
  end
end
