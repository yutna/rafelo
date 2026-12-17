require "rails_helper"

RSpec.describe "Fixture drift" do
  def manifest_keys(path)
    relative = path.delete_prefix("#{Rails.root}/")
    Rafelo::Core::PermissionManifest.load_file(path, display_path: relative).keys
  end

  it "offers every permission key declared by a module manifest" do
    grants = JSON.parse(Rails.root.join("config/grants.json").read).fetch("grants")
    manifests = Dir[Rails.root.join("engines/*/config/permissions.yml")]

    manifests.each do |path|
      manifest_keys(path).each do |key|
        expect(grants).to include(key),
                           "config/grants.json is missing #{key} declared by #{path}; run npm run permissions:generate"
      end
    end
  end

  # The generator rebuilds the keys of every manifest prefix, so a permission
  # that a manifest no longer declares must not survive in the catalog.
  it "keeps no grant that a manifest prefix no longer declares" do
    grants = JSON.parse(Rails.root.join("config/grants.json").read).fetch("grants")
    declared = Dir[Rails.root.join("engines/*/config/permissions.yml")].flat_map { |path| manifest_keys(path) }
    owned = declared.map { |key| key.split(":").first }.uniq

    stale = grants.select { |grant| owned.include?(grant.split(":").first) } - declared
    expect(stale).to eq([]),
                       "config/grants.json keeps #{stale.join(", ")} for a manifest prefix that no longer declares it; " \
                       "run npm run permissions:generate"
  end
end
