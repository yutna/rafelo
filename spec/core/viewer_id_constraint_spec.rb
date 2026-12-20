require "rails_helper"
require Rails.root.join("engines/core/db/migrate/20261220000000_add_viewer_id_presence_checks")
require Rails.root.join("engines/core/db/migrate/20261220000100_validate_viewer_id_presence_checks")

RSpec.describe "Viewer id database checks" do
  it "rejects a blank viewer_id in core_sessions" do
    expect do
      Rafelo::Core::Session.insert_all!([
        { token_digest: "viewer-check-1", viewer_id: "", expires_at: Time.current }
      ])
    end.to raise_error(ActiveRecord::StatementInvalid, /core_sessions_viewer_id_not_blank/)
  end

  it "rejects a blank viewer_id in core_exports" do
    expect do
      Rafelo::Core::Export.insert_all!([
        { viewer_id: "", filename: "blank.csv", expires_at: 1.hour.from_now }
      ])
    end.to raise_error(ActiveRecord::StatementInvalid, /core_exports_viewer_id_not_blank/)
  end

  it "rejects a blank viewer_id in core_idempotency_keys" do
    expect do
      Rafelo::Core::IdempotencyKey.insert_all!([
        {
          token_digest: "viewer-check-2", viewer_id: "", payload_digest: "payload",
          expires_at: 1.hour.from_now
        }
      ])
    end.to raise_error(ActiveRecord::StatementInvalid, /core_idempotency_keys_viewer_id_not_blank/)
  end

  it "keeps legacy constraints NOT VALID when blank rows exist and validates once they are cleaned" do
    connection = ActiveRecord::Base.connection
    checks = ValidateViewerIdPresenceChecks::CHECKS
    validated_states = lambda do
      names = checks.values.map { |name| connection.quote(name) }.join(", ")
      connection.select_rows("SELECT conname, convalidated FROM pg_constraint WHERE conname IN (#{names})").to_h
    end

    connection.transaction(requires_new: true) do
      checks.each do |table, name|
        connection.execute("ALTER TABLE #{table} DROP CONSTRAINT #{name}")
      end
      Rafelo::Core::Session.insert_all!([
        { token_digest: "legacy-blank-viewer-session", viewer_id: "", expires_at: Time.current }
      ])
      Rafelo::Core::Export.insert_all!([
        { viewer_id: "", filename: "legacy-blank.csv", expires_at: 1.hour.from_now }
      ])
      Rafelo::Core::IdempotencyKey.insert_all!([
        {
          token_digest: "legacy-blank-viewer-key", viewer_id: "", payload_digest: "payload",
          expires_at: 1.hour.from_now
        }
      ])

      AddViewerIdPresenceChecks.new.exec_migration(connection, :up)
      expect { ValidateViewerIdPresenceChecks.new.exec_migration(connection, :up) }.not_to raise_error
      expect(validated_states.call).to eq(checks.values.index_with(false))

      Rafelo::Core::Session.where(viewer_id: "").delete_all
      Rafelo::Core::Export.where(viewer_id: "").delete_all
      Rafelo::Core::IdempotencyKey.where(viewer_id: "").delete_all
      ValidateViewerIdPresenceChecks.new.exec_migration(connection, :up)
      expect(validated_states.call).to eq(checks.values.index_with(true))
      raise ActiveRecord::Rollback
    end
  end
end
