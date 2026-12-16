require "rails_helper"

RSpec.describe Rafelo::Core::AcceptHeader do
  def parsed(header)
    described_class.parse(header)
  end

  it "drops only the malformed entry and keeps the valid ones in order" do
    header = parsed("application/json, text/plain, bogus")

    expect(header.preferred_json?).to be(true)
    expect(header.to_header).to eq("application/json, text/plain")
  end

  it "reads q case-insensitively anywhere in the parameters" do
    expect(parsed("application/json;version=1;q=0").preferred_json?).to be(false)
    expect(parsed("application/json;Q=0").preferred_json?).to be(false)
    expect(parsed("application/json;version=1;Q=0.9, text/html;q=0.1").preferred_json?).to be(true)
    expect(parsed(%(application/json;note="a;b";q=0)).preferred_json?).to be(false)
    expect(parsed(%(text/html;note="a,b";q=0.1, application/json)).preferred_json?).to be(true)
  end

  it "keeps the earliest entry on a quality tie and refuses wildcards" do
    expect(parsed("application/json, text/plain").preferred_json?).to be(true)
    expect(parsed("text/plain, application/json").preferred_json?).to be(false)
    expect(parsed("*/*").preferred_json?).to be(false)
    expect(parsed("application/*, application/json;q=0.9").preferred_json?).to be(false)
  end

  it "treats an invalid-byte header as having no entries" do
    header = parsed("\xE0\xA4".dup.force_encoding("UTF-8"))

    expect(header).to be_empty
    expect(header.to_header).to eq("")
  end

  it "reads the preferred HTML media type with the same q rules as JSON" do
    expect(parsed("text/html, application/json;Q=0").preferred_media_type).to eq("text/html")
    expect(parsed("text/html, application/json;Q=0").preferred_html?).to be(true)
    expect(parsed("text/html;q=0.9, application/json;version=1;q=0").preferred_html?).to be(true)
    expect(parsed("application/json;version=1;Q=0, application/xhtml+xml").preferred_html?).to be(true)
    expect(parsed("text/html;q=0.5, application/json;q=0.9").preferred_media_type).to eq("application/json")
    expect(parsed("text/html;q=0.5, application/json;q=0.9").preferred_html?).to be(false)
    expect(parsed("text/xml, application/xml, application/xhtml+xml, text/html;q=0.9, */*;q=0.5").preferred_html?).to be(true)
  end

  it "refuses a wildcard, refused or missing preferred media type for HTML" do
    expect(parsed("text/*").preferred_media_type).to be_nil
    expect(parsed("*/*").preferred_html?).to be(false)
    expect(parsed("text/html;q=0").preferred_html?).to be(false)
    expect(parsed("").preferred_html?).to be(false)
    expect(parsed("application/xml").preferred_html?).to be(false)
  end
end
