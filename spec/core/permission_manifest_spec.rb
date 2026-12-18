require "rails_helper"

RSpec.describe Rafelo::Core::PermissionManifest do
  def parse(content)
    described_class.parse(content, path: "engines/billing/config/permissions.yml")
  end

  def invalid(content)
    parse(content)
    raise "expected manifest to be invalid"
  rescue Rafelo::Core::PermissionManifest::Invalid => error
    error
  end

  it "PM1 reads keys in file order and names each constant" do
    manifest = parse("billing:\n  invoice: [read, create]\n  customer: [read]\n")

    expect(manifest.keys).to eq(
      [ "billing:invoice:read", "billing:invoice:create", "billing:customer:read" ]
    )
    expect(manifest.entries.map(&:constant)).to eq(%w[INVOICE_READ INVOICE_CREATE CUSTOMER_READ])
  end

  it "PM2 accepts an empty file and empty mappings or lists with no keys" do
    [
      "",
      "# comment only\n",
      "---\n",
      "# comment plus marker\n---\n",
      "billing: {}\n",
      "billing:\n",
      "billing:\n  invoice: []\n"
    ].each do |content|
      manifest = parse(content)

      expect(manifest.keys).to eq([]), "expected #{content.inspect} to declare no keys"
    end
  end

  it "PM3 refuses a scalar action string and asks for a list" do
    error = invalid("billing:\n  invoice: read\n")

    expect(error.row).to eq("PM3")
    expect(error.yaml_path).to eq("billing.invoice")
    expect(error.message).to include("engines/billing/config/permissions.yml", "PM3", "invoice: [read]")
  end

  it "PM4 refuses a resource with no value" do
    error = invalid("billing:\n  payment:\n")

    expect(error.row).to eq("PM4")
    expect(error.message).to include("billing.payment", "payment")
  end

  it "PM5 refuses a resource whose value is a mapping or another scalar" do
    [ "billing:\n  invoice: { read: true }\n", "billing:\n  invoice: 3\n" ].each do |content|
      error = invalid(content)

      expect(error.row).to eq("PM5")
      expect(error.message).to include("billing.invoice")
    end
  end

  it "PM6 refuses a non-string action and says to quote it" do
    error = invalid("billing:\n  invoice: [read, 1]\n")
    expect(error.row).to eq("PM6")
    expect(error.message).to include("1", "quote")

    error = invalid("billing:\n  invoice: [read, on]\n")
    expect(error.row).to eq("PM6")
    expect(error.message).to include("true", "quote")

    expect(parse("billing:\n  invoice: [read, \"on\"]\n").keys).to include("billing:invoice:on")
  end

  it "PM7 refuses a segment outside [a-z][a-z0-9_]* and a non-string mapping key" do
    [
      "Read:\n  invoice: [read]\n",
      "billing:\n  read-only: [read]\n",
      "billing:\n  invoice: [\"\"]\n",
      "billing:\n  1: [read]\n"
    ].each do |content|
      error = invalid(content)

      expect(error.row).to eq("PM7")
      expect(error.message).to include("must match [a-z][a-z0-9_]*")
    end
  end

  it "PM8 refuses the same action twice in one list" do
    error = invalid("billing:\n  invoice: [read, read]\n")

    expect(error.row).to eq("PM8")
    expect(error.message).to include('"read"', "twice")
  end

  it "PM9 refuses a repeated prefix or resource key and names both lines" do
    error = invalid("billing:\n  invoice: [read]\n  invoice: [update]\n")
    expect(error.row).to eq("PM9")
    expect(error.message).to include("billing.invoice", "lines 2 and 3")

    error = invalid("billing:\n  invoice: [read]\nbilling:\n  invoice: [update]\n")
    expect(error.row).to eq("PM9")
    expect(error.message).to include("billing", "lines 1 and 3")
  end

  it "PM10 refuses two keys that give the same constant" do
    error = invalid("billing:\n  invoice_line: [read]\n  invoice: [line_read]\n")
    expect(error.row).to eq("PM10")
    expect(error.message).to include(
      "billing:invoice_line:read", "billing:invoice:line_read", "INVOICE_LINE_READ"
    )

    error = invalid("billing:\n  invoice: [read]\npayments:\n  invoice: [read]\n")
    expect(error.row).to eq("PM10")
    expect(error.message).to include("billing:invoice:read", "payments:invoice:read", "INVOICE_READ")
  end

  it "PM11 refuses a non-mapping top level, an alias, a refused tag and a syntax error" do
    [
      "- billing\n",
      "text\n",
      "billing: &actions [read]\nother: *actions\n",
      "billing:\n  invoice: !ruby/object:Object {}\n",
      "billing:\n  invoice: !!set\n    read: null\n",
      "billing:\n  invoice: [read\n"
    ].each do |content|
      expect(invalid(content).row).to eq("PM11"), "expected #{content.inspect} to be PM11"
    end

    expect(parse("billing:\n  invoice: &actions [!!str read]\n").keys).to eq([ "billing:invoice:read" ])
  end

  it "PM11 refuses a stream with more than one YAML document" do
    [
      "billing:\n  invoice: [read]\n---\nother:\n  item: [read]\n",
      "---\nbilling: {}\n---\n"
    ].each do |content|
      error = invalid(content)

      expect(error.row).to eq("PM11")
      expect(error.message).to include("expected one YAML document")
    end
  end

  it "PM12 exposes the manifest prefixes for the cop" do
    expect(parse("billing:\n  invoice: [read]\npayments: {}\n").prefixes).to eq(%w[billing payments])
  end
end
