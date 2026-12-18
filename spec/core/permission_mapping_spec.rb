require "rails_helper"
require "tmpdir"

RSpec.describe Rafelo::Core::PermissionMapping do
  def load_yaml(content = nil)
    Dir.mktmpdir("permission-mapping-") do |dir|
      path = File.join(dir, "permission_mapping.yml")
      File.write(path, content) unless content.nil?
      return described_class.load(path, display_path: "config/permission_mapping.yml")
    end
  end

  it "treats an absent or empty file as the identity" do
    absent = load_yaml
    empty = load_yaml("# config/permission_mapping.yml\n# comments only\n")

    expect(absent.map([ "INVOICE_CLERK" ])).to eq([ "INVOICE_CLERK" ])
    expect(empty.map([ "INVOICE_CLERK" ])).to eq([ "INVOICE_CLERK" ])
  end

  it "maps a listed role to its keys and passes an unlisted grant through" do
    mapping = load_yaml(<<~YAML)
      INVOICE_CLERK: ["billing:invoice:read", "billing:invoice:create"]
    YAML

    expect(mapping.map([ "INVOICE_CLERK", "catalog:item:read", "UNKNOWN_CLERK" ])).to eq(
      [ "billing:invoice:read", "billing:invoice:create", "catalog:item:read", "UNKNOWN_CLERK" ]
    )
  end

  it "loads the shipped config file as the identity" do
    mapping = Rails.application.config.x.permission_mapping

    expect(mapping).to be_a(described_class)
    expect(mapping.map([ "INVOICE_CLERK" ])).to eq([ "INVOICE_CLERK" ])
  end

  describe "boot validation" do
    it "refuses a non-mapping document" do
      [ "- billing\n", "text\n", "42\n" ].each do |content|
        expect { load_yaml(content) }
          .to raise_error(ArgumentError, /config\/permission_mapping\.yml: top level must be a mapping/)
      end
    end

    it "refuses explicit null and empty documents instead of treating them as the identity" do
      [ "null\n", "~\n", "---\n" ].each do |content|
        expect { load_yaml(content) }
          .to raise_error(ArgumentError, /config\/permission_mapping\.yml: top level must be a mapping/)
      end
    end

    it "refuses duplicate keys instead of keeping the last value" do
      content = "INVOICE_CLERK: [billing:invoice:read]\nINVOICE_CLERK: [billing:invoice:create]\n"

      expect { load_yaml(content) }
        .to raise_error(ArgumentError, /config\/permission_mapping\.yml: duplicate key "INVOICE_CLERK" at lines 1 and 2/)
    end

    it "refuses multiple YAML documents" do
      content = "INVOICE_CLERK: [billing:invoice:read]\n---\nINVOICE_OTHER: [billing:invoice:create]\n"

      expect { load_yaml(content) }
        .to raise_error(ArgumentError, /config\/permission_mapping\.yml: must contain one YAML document/)
    end

    it "refuses a key that is not a non-empty string" do
      [ "1: [billing:invoice:read]\n", "true: [billing:invoice:read]\n", "\"\": [billing:invoice:read]\n" ].each do |content|
        expect { load_yaml(content) }
          .to raise_error(ArgumentError, /config\/permission_mapping\.yml: key .* must be a non-empty string/)
      end
    end

    it "refuses a value that is not a list of grants" do
      [ "INVOICE_CLERK: billing:invoice:read\n",
        "INVOICE_CLERK:\n  billing:invoice:read: true\n",
        "INVOICE_CLERK:\n" ].each do |content|
        expect { load_yaml(content) }
          .to raise_error(ArgumentError, /config\/permission_mapping\.yml: value for "INVOICE_CLERK" must be a list of grants/)
      end
    end

    it "refuses a listed grant that does not match PermissionSet::GRANT" do
      [ "billing", "billing:invoice", "*:*", "Billing:Invoice:Read", "1" ].each do |grant|
        expect { load_yaml("INVOICE_CLERK: [\"#{grant}\"]\n") }
          .to raise_error(ArgumentError, /config\/permission_mapping\.yml: grant .* for "INVOICE_CLERK" must match/)
      end
    end

    it "refuses malformed YAML and aliases" do
      expect { load_yaml("INVOICE_CLERK: [\n") }
        .to raise_error(ArgumentError, /config\/permission_mapping\.yml: YAML error/)

      expect { load_yaml("default: &grants [billing:invoice:read]\nINVOICE_CLERK: *grants\n") }
        .to raise_error(ArgumentError, /config\/permission_mapping\.yml: YAML error/)
    end
  end
end
