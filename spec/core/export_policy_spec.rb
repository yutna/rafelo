require "rails_helper"

RSpec.describe Rafelo::Core::ExportPolicy do
  let(:owner) { Struct.new(:viewer).new(Struct.new(:id).new(7)) }
  let(:other) { Struct.new(:viewer).new(Struct.new(:id).new(8)) }
  let(:export) { Rafelo::Core::Export.new(viewer_id: "7", expires_at: 1.hour.from_now) }

  it "allows the owner of a live export" do
    expect(described_class.new(owner, export).show?).to be(true)
  end

  it "denies another viewer's live export" do
    expect(described_class.new(other, export).show?).to be(false)
  end

  it "denies an expired export" do
    export.expires_at = 1.minute.ago

    expect(described_class.new(owner, export).show?).to be(false)
  end
end

RSpec.describe Rafelo::Core::ExportFilePolicy do
  let(:export) { Rafelo::Core::Export.new(expires_at: 1.hour.from_now) }

  it "allows a live record" do
    expect(described_class.new(nil, export).show?).to be(true)
  end

  it "denies an expired record" do
    export.expires_at = 1.minute.ago

    expect(described_class.new(nil, export).show?).to be(false)
  end
end
