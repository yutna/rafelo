require "rails_helper"

RSpec.describe Rafelo::Core::DateFormatter do
  it "shows a Buddhist Era year in Thai and keeps the Gregorian year in English" do
    date = Date.new(2026, 11, 11)

    expect(described_class.format(date, locale: :th)).to eq("11 พฤศจิกายน 2569")
    expect(described_class.format(date, locale: :en)).to eq("11 November 2026")
  end

  it "formats a timestamp in the display zone and keeps a calendar date unchanged" do
    Time.use_zone("Asia/Bangkok") do
      expect(described_class.format("2026-12-31T20:00:00Z", locale: :th)).to eq("1 มกราคม 2570")
      expect(described_class.format(Time.utc(2026, 12, 31, 20), locale: :th)).to eq("1 มกราคม 2570")
      expect(described_class.format(DateTime.parse("2026-12-31T20:00:00Z"), locale: :th)).to eq("1 มกราคม 2570")
      expect(described_class.format(Time.zone.parse("2026-12-31T20:00:00Z"), locale: :th)).to eq("1 มกราคม 2570")
      expect(described_class.format("2026-12-31T20:00:00Z", locale: :en)).to eq("1 January 2027")
      expect(described_class.format(Date.new(2026, 12, 31), locale: :th)).to eq("31 ธันวาคม 2569")
      expect(described_class.format("2026-12-31", locale: :th)).to eq("31 ธันวาคม 2569")
    end
  end

  it "writes month names from the catalog of a third configured locale" do
    allow(I18n.config).to receive_messages(
      available_locales: %i[en th ja],
      available_locales_set: Set.new(%i[en th ja]).merge(%w[en th ja])
    )
    I18n.backend.store_translations(
      :ja,
      core: {
        date: {
          months: {
            january: "1月", february: "2月", march: "3月", april: "4月",
            may: "5月", june: "6月", july: "7月", august: "8月",
            september: "9月", october: "10月", november: "11月", december: "12月"
          }
        }
      }
    )

    expect(described_class.format(Date.new(2026, 1, 11), locale: :ja)).to eq("11 1月 2026")
    expect(described_class.format(Date.new(2026, 12, 31), locale: :ja)).to eq("31 12月 2026")
  ensure
    I18n.backend.reload!
  end
end
