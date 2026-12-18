require "rails_helper"

RSpec.describe "Fixture drift" do
  def manifest(path)
    relative = path.delete_prefix("#{Rails.root}/")
    Rafelo::Core::PermissionManifest.load_file(path, display_path: relative)
  end

  it "offers every permission key declared by a module manifest" do
    grants = JSON.parse(Rails.root.join("config/grants.json").read).fetch("grants")
    manifests = Dir[Rails.root.join("engines/*/config/permissions.yml")]

    manifests.each do |path|
      manifest(path).keys.each do |key|
        expect(grants).to include(key),
                           "config/grants.json is missing #{key} declared by #{path}; run npm run permissions:generate"
      end
    end
  end

  # The generator rebuilds the keys of every manifest prefix, so a permission
  # that a manifest no longer declares must not survive in the catalog.
  it "keeps no grant that a manifest prefix no longer declares" do
    grants = JSON.parse(Rails.root.join("config/grants.json").read).fetch("grants")
    manifests = Dir[Rails.root.join("engines/*/config/permissions.yml")].map { |path| manifest(path) }
    declared = manifests.flat_map(&:keys)
    owned = (manifests.flat_map(&:prefixes) + declared.map { |key| key.split(":").first }).uniq

    stale = grants.select { |grant| owned.include?(grant.split(":").first) } - declared
    expect(stale).to eq([]),
                       "config/grants.json keeps #{stale.join(", ")} for a manifest prefix that no longer declares it; " \
                       "run npm run permissions:generate"
  end
end
