require "rails_helper"
require "active_support/testing/time_helpers"

RSpec.describe Rafelo::Core::IdempotencyClaim do
  include ActiveSupport::Testing::TimeHelpers

  it "derives the key from the viewer and token, not the payload" do
    viewer = Struct.new(:id, :name).new(7, "Ada")
    session, = Rafelo::Core::Session.start(
      viewer: viewer, access_token: "a", refresh_token: "r", access_expires_at: 5.minutes.from_now
    )
    token = Rafelo::Core::FormToken.issue(session_id: session.id)
    controller = double("controller", response: double(location: "/en/done"))
    allow(controller).to receive(:redirect_after_write)
    allow(controller).to receive(:redirect_to)

    first = described_class.call(controller, token: token, payload: { name: "ada" }, back: "/en/form",
                                 session_id: session.id, viewer_id: viewer.id) { :ok }
    second = described_class.call(controller, token: token, payload: { name: "grace" }, back: "/en/form",
                                  session_id: session.id, viewer_id: viewer.id) { :ok }

    expect(first).to eq(:performed)
    expect(second).to eq(:handled)
    expect(controller).to have_received(:redirect_after_write).once
  end

  it "keeps the row retention at least one session lifetime plus a margin" do
    config = Rails.application.config.x
    expect(Rafelo::Core::FormToken.retention.to_i)
      .to be >= (config.sessions.absolute_timeout_seconds + 60)
  end
  it "records an ambiguous failure as unknown without an idempotent upstream" do
    expect(claim_outcome(upstream_idempotent: false)).to eq("unknown")
  end

  it "records an ambiguous failure as failed for an idempotent upstream" do
    expect(claim_outcome(upstream_idempotent: true)).to eq("failed")
  end

  it "writes claimed_at from the database clock when the application clock runs ahead" do
    viewer = Struct.new(:id, :name).new(7, "Ada")
    session, = Rafelo::Core::Session.start(
      viewer: viewer, access_token: "a", refresh_token: "r", access_expires_at: 5.minutes.from_now
    )
    token = Rafelo::Core::FormToken.issue(session_id: session.id)
    controller = double("controller", response: double(location: "/en/done"))
    allow(controller).to receive(:redirect_after_write)
    allow(controller).to receive(:redirect_to)

    travel_to(1.hour.from_now) do
      catch(:abort_claim) do
        described_class.call(controller, token: token, payload: { name: "ada" }, back: "/en/form",
                             session_id: session.id, viewer_id: viewer.id) { throw :abort_claim }
      end
      row = Rafelo::Core::IdempotencyKey.find_by!(token_digest: Digest::SHA256.hexdigest(token))
      database_now = Rafelo::Core::IdempotencyKey.connection.select_value("SELECT now()")

      expect(row.status).to eq("pending")
      expect(row.claimed_at).to be_within(5.seconds).of(database_now)
      expect(described_class.call(controller, token: token, payload: { name: "ada" }, back: "/en/form",
                                  session_id: session.id, viewer_id: viewer.id) { :ok }).to eq(:handled)
    end
  end

  it "takes over a row stale by the database clock when the application clock runs behind" do
    viewer = Struct.new(:id, :name).new(7, "Ada")
    session, = Rafelo::Core::Session.start(
      viewer: viewer, access_token: "a", refresh_token: "r", access_expires_at: 5.minutes.from_now
    )
    token = Rafelo::Core::FormToken.issue(session_id: session.id)
    controller = double("controller", response: double(location: "/en/done"))
    allow(controller).to receive(:redirect_after_write)
    allow(controller).to receive(:redirect_to)

    catch(:abort_claim) do
      described_class.call(controller, token: token, payload: { name: "ada" }, back: "/en/form",
                           session_id: session.id, viewer_id: viewer.id) { throw :abort_claim }
    end
    Rafelo::Core::IdempotencyKey.update_all(claimed_at: Arel.sql("now() - interval '10 minutes'"))

    travel_to(1.hour.ago) do
      expect(described_class.call(controller, token: token, payload: { name: "ada" }, back: "/en/form",
                                  session_id: session.id, viewer_id: viewer.id) { :ok }).to eq(:performed)
    end

    row = Rafelo::Core::IdempotencyKey.find_by!(token_digest: Digest::SHA256.hexdigest(token))
    database_now = Rafelo::Core::IdempotencyKey.connection.select_value("SELECT now()")
    expect(row.status).to eq("succeeded")
    expect(row.claimed_at).to be_within(5.seconds).of(database_now)
  end

  def claim_outcome(upstream_idempotent:)
    viewer = Struct.new(:id, :name).new(7, "Ada")
    session, = Rafelo::Core::Session.start(
      viewer: viewer, access_token: "a", refresh_token: "r", access_expires_at: 5.minutes.from_now
    )
    token = Rafelo::Core::FormToken.issue(session_id: session.id)
    controller = double("controller", response: double(location: "/en/done"))
    allow(controller).to receive(:redirect_after_write)
    allow(controller).to receive(:redirect_to)
    expect do
      described_class.call(
        controller, token: token, payload: { name: "ada" }, back: "/en/form",
        session_id: session.id, viewer_id: viewer.id,
        upstream_idempotent: upstream_idempotent
      ) { raise Rafelo::Core::ApplicationError.new("upstream.timeout") }
    end.to raise_error(Rafelo::Core::ApplicationError)

    Rafelo::Core::IdempotencyKey.find_by(token_digest: Digest::SHA256.hexdigest(token)).status
  end
end
