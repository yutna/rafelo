require "rails_helper"

RSpec.describe Rafelo::Core::Downloads do
  it "defaults when the app-owned core.yml predates the key" do
    expect(described_class.max_concurrent({})).to eq(2)
    expect(described_class.max_concurrent({ downloads: nil })).to eq(2)
    expect(described_class.max_concurrent({ downloads: {} })).to eq(2)
    expect(described_class.max_concurrent({ downloads: { max_concurrent: nil } })).to eq(2)
    expect(described_class.max_concurrent(nil)).to eq(2)
  end

  it "keeps a configured positive value" do
    expect(described_class.max_concurrent({ downloads: { max_concurrent: 4 } })).to eq(4)
  end

  it "reads the string keys YAML.safe_load returns" do
    expect(described_class.max_concurrent({ "downloads" => { "max_concurrent" => 4 } })).to eq(4)
    expect(described_class.max_concurrent({ "downloads" => {} })).to eq(2)
    expect { described_class.max_concurrent({ "downloads" => "two" }) }
      .to raise_error(ArgumentError, /downloads must be a mapping/)
    expect { described_class.max_concurrent({ "downloads" => { "max_concurrent" => "two" } }) }
      .to raise_error(ArgumentError, /positive integer/)
  end

  it "raises on a malformed mapping or value" do
    expect { described_class.max_concurrent({ downloads: "two" }) }
      .to raise_error(ArgumentError, /downloads must be a mapping/)
    expect { described_class.max_concurrent({ downloads: { max_concurrent: "two" } }) }
      .to raise_error(ArgumentError, /positive integer/)
    expect { described_class.max_concurrent({ downloads: { max_concurrent: 0 } }) }
      .to raise_error(ArgumentError, /positive integer/)
  end
end
