require "rails_helper"

RSpec.describe Rafelo::Core::Viewer do
  it "normalizes the id to a string identity" do
    viewer = described_class.new(id: 7, name: "Ada")

    expect(viewer.id).to eq("7")
    expect(viewer.name).to eq("Ada")
    expect(viewer).to eq(described_class.new(id: "7", name: "Ada"))
  end

  it "accepts positional arguments like the Data value it replaces" do
    viewer = described_class.new("7", "Ada")

    expect(viewer.id).to eq("7")
    expect(viewer.name).to eq("Ada")
  end

  [ "", "   ", nil ].each do |blank|
    it "refuses a blank id #{blank.inspect} as an invariant" do
      expect { described_class.new(id: blank, name: "Ada") }
        .to raise_error(ArgumentError, /viewer id/)
    end
  end

  it "refuses a missing or unknown keyword" do
    expect { described_class.new(id: "7") }.to raise_error(ArgumentError, /name/)
    expect { described_class.new(id: "7", name: "Ada", admin: true) }.to raise_error(ArgumentError, /admin/)
  end

  it "refuses to change an existing viewer to a blank id" do
    viewer = described_class.new(id: "7", name: "Ada")

    expect { viewer.with(id: "") }.to raise_error(ArgumentError, /viewer id/)
  end
end
