require "rails_helper"

RSpec.describe Rafelo::Core::SessionRefresher do
  let(:viewer) { Struct.new(:id, :name).new(7, "Ada") }
  let(:result) do
    Rafelo::Core::AuthGateway::Result.new(
      viewer: viewer,
      access_token: "winner-access",
      refresh_token: "winner-refresh",
      access_expires_at: 5.minutes.from_now,
      grants: [ "billing:invoice:create" ]
    )
  end

  def start_session
    session, = Rafelo::Core::Session.start(
      viewer: viewer,
      access_token: "old-access",
      refresh_token: "old-refresh",
      access_expires_at: 10.seconds.from_now,
      grants: [ "billing:invoice:read" ]
    )
    session.update_column(:grants_refreshed_at, 10.minutes.ago)
    session
  end

  it "cannot be built without the deadline it needs" do
    expect do
      described_class.new(session: nil, gateway: nil, timeout: 0)
    end.to raise_error(ArgumentError, /missing keyword: :deadline/)
  end

  it "bounds the winner by monotonic time from before the claim, not the wall clock" do
    session = start_session
    gateway = Class.new do
      attr_reader :remaining

      def initialize(result)
        @result = result
      end

      def refresh(refresh_token:, deadline: nil)
        @remaining = deadline.remaining
        @result
      end
    end.new(result)
    allow(Time).to receive(:current).and_return(Time.zone.now - 5.seconds)

    described_class.new(
      session: session, gateway: gateway, timeout: 15, force: true,
      deadline: Rafelo::Core::RequestDeadline.new(30)
    ).call

    expect(gateway.remaining).to be_between(13.0, 14.0)
  end

  it "returns the successor token when another caller wins the refresh race" do
    session = start_session
    gateway = Class.new do
      def initialize(session_id:, result:)
        @session_id = session_id
        @result = result
      end

      def refresh(refresh_token:, deadline: nil)
        successor = Rafelo::Core::Session.find(@session_id)
        successor.update_column(:refreshing_since, 2.minutes.ago)
        successor.reload
        version = successor.claim_refresh!(timeout: 15)
        successor.complete_refresh!(
          version: version,
          access_token: "successor-access",
          refresh_token: "successor-refresh",
          access_expires_at: 5.minutes.from_now
        )
        successor.replace_grants!([ "billing:invoice:read" ], generation: successor.grants_generation)
        @result
      end
    end.new(session_id: session.id, result: result)

    token = described_class.new(session: session, gateway: gateway, timeout: 15, deadline: Rafelo::Core::RequestDeadline.new(30)).call

    expect(token).to eq("successor-access")
    expect(Rafelo::Core::Session.exists?(session.id)).to be(true)
    expect(Rafelo::Core::Session.find(session.id).access_token).to eq("successor-access")
  end

  it "maps refreshed upstream grants through config/permission_mapping.yml before storing them" do
    session = start_session
    allow(Rafelo::Core::PermissionMapping).to receive(:current)
      .and_return(Rafelo::Core::PermissionMapping.new({ "INVOICE_CLERK" => [ "billing:invoice:create" ] }))
    mapped_result = Rafelo::Core::AuthGateway::Result.new(
      viewer: viewer,
      access_token: "winner-access",
      refresh_token: "winner-refresh",
      access_expires_at: 5.minutes.from_now,
      grants: [ "INVOICE_CLERK", "billing:invoice:read" ]
    )
    gateway = Class.new do
      def initialize(result)
        @result = result
      end

      def refresh(refresh_token:, deadline: nil)
        @result
      end
    end.new(mapped_result)

    described_class.new(
      session: session, gateway: gateway, timeout: 15,
      deadline: Rafelo::Core::RequestDeadline.new(30)
    ).call

    expect(Rafelo::Core::Session.find(session.id).permission_grants)
      .to eq([ "billing:invoice:create", "billing:invoice:read" ])
  end

  it "forces a refresh when the caller saw a 401 on a locally fresh token" do
    session = Rafelo::Core::Session.start(
      viewer: viewer,
      access_token: "old-access",
      refresh_token: "old-refresh",
      access_expires_at: 5.minutes.from_now,
      grants: [ "billing:invoice:read" ]
    ).first
    calls = 0
    gateway = Class.new do
      attr_reader :calls

      def initialize(result)
        @result = result
        @calls = 0
      end

      def refresh(refresh_token:, deadline: nil)
        @calls += 1
        @result
      end
    end.new(result)

    token = described_class.new(session: session, gateway: gateway, timeout: 15, force: true, deadline: Rafelo::Core::RequestDeadline.new(30)).call

    expect(token).to eq("winner-access")
    expect(gateway.calls).to eq(1)
    expect(session.reload.access_token).to eq("winner-access")
  end

  it "times out the loser wait at the request deadline" do
    session = start_session
    session.update_column(:refreshing_since, Time.current)
    gateway = Class.new do
      def refresh(refresh_token:, deadline: nil)
        raise "a loser must not refresh"
      end
    end.new

    expect do
      described_class.new(
        session: session, gateway: gateway, timeout: 15, wait: 30,
        deadline: Rafelo::Core::RequestDeadline.new(0.01)
      ).call
    end.to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("upstream.timeout") }
  end

  it "maps a session deleted during refresh to auth.expired" do
    session = start_session
    gateway = Class.new do
      def initialize(session_id:, result:)
        @session_id = session_id
        @result = result
      end

      def refresh(refresh_token:, deadline: nil)
        Rafelo::Core::Session.find(@session_id).destroy
        @result
      end
    end.new(session_id: session.id, result: result)

    expect do
      described_class.new(session: session, gateway: gateway, timeout: 15, deadline: Rafelo::Core::RequestDeadline.new(30)).call
    end.to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("auth.expired") }
  end

  it "stores the refreshed tokens encrypted through the model" do
    session = start_session
    gateway = Class.new do
      def initialize(result)
        @result = result
      end

      def refresh(refresh_token:, deadline: nil)
        @result
      end
    end.new(result)

    described_class.new(
      session: session, gateway: gateway, timeout: 15,
      deadline: Rafelo::Core::RequestDeadline.new(30)
    ).call

    reloaded = Rafelo::Core::Session.find(session.id)
    expect(reloaded.access_token).to eq("winner-access")
    expect(reloaded.refresh_token).to eq("winner-refresh")
    raw = Rafelo::Core::Session.connection.select_one(
      "SELECT access_token, refresh_token FROM core_sessions WHERE id = #{session.id}"
    )
    expect(raw["access_token"]).not_to eq("winner-access")
    expect(raw["refresh_token"]).not_to eq("winner-refresh")
    expect(raw["access_token"]).to be_present
    expect(raw["refresh_token"]).to be_present
  end
end
