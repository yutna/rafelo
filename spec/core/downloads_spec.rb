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
      .to raise_error(ArgumentError, /downloads must be a mapping with max_concurrent and idle_timeout_seconds/)
    expect { described_class.max_concurrent({ "downloads" => { "max_concurrent" => "two" } }) }
      .to raise_error(ArgumentError, /positive integer/)
  end

  it "raises on a malformed mapping or value" do
    expect { described_class.max_concurrent({ downloads: "two" }) }
      .to raise_error(ArgumentError, /downloads must be a mapping with max_concurrent and idle_timeout_seconds/)
    expect { described_class.max_concurrent({ downloads: { max_concurrent: "two" } }) }
      .to raise_error(ArgumentError, /positive integer/)
    expect { described_class.max_concurrent({ downloads: { max_concurrent: 0 } }) }
      .to raise_error(ArgumentError, /positive integer/)
  end

  it "defaults the stored-export idle timeout when the key is absent" do
    expect(described_class.idle_timeout_seconds({})).to eq(30)
    expect(described_class.idle_timeout_seconds({ downloads: {} })).to eq(30)
    expect(described_class.idle_timeout_seconds({ "downloads" => { "idle_timeout_seconds" => 12 } })).to eq(12)
    expect { described_class.idle_timeout_seconds({ downloads: { idle_timeout_seconds: 0 } }) }
      .to raise_error(ArgumentError, /downloads.idle_timeout_seconds must be a positive integer/)
  end

  it "sizes the stored-export absolute cap from max_bytes at a slow rate" do
    expect(described_class.max_stream_seconds(64 * 1024 * 10, 1)).to eq(10.0)
    expect(described_class.max_stream_seconds(1024, 30)).to eq(60.0)
  end
end
