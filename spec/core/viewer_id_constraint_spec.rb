require "rails_helper"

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
end
