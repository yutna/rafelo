require "rails_helper"
require "socket"
require "timeout"

RSpec.describe "Session refresh claim bound", :concurrency, truncate: %w[core_sessions] do
  let(:viewer) { Struct.new(:id, :name).new(7, "Ada") }

  it "cuts a trickled refresh at its claim and a second claimant does not reuse the refresh token" do
    WebMock.allow_net_connect!
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    requests = []
    mutex = Mutex.new
    socket = nil
    handler = Thread.new do
      socket = server.accept
      mutex.synchronize { requests << socket.readpartial(4096) }
      socket.write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 500\r\n\r\n")
      100.times do
        socket.write(" ")
        socket.flush
        sleep 0.05
      end
    rescue Errno::EPIPE, Errno::ECONNRESET, IOError
      nil
    ensure
      socket&.close
    end
    base = Rails.application.config.x.upstreams.fetch(:api)
    config = Rafelo::Core::UpstreamConfig.new(
      base_url: "http://127.0.0.1:#{port}",
      open_timeout: 1,
      read_timeout: 5,
      write_timeout: 1,
      max_concurrent_calls: 2,
      max_response_bytes: 10_000,
      retry_budget: 0,
      idempotency_keys: false,
      service_token_gateways: [],
      breaker: base.breaker
    )
    allow(Rails.application.config.x).to receive(:upstreams).and_return({ api: config })
    session, = Rafelo::Core::Session.start(
      viewer: viewer,
      access_token: "old-access",
      refresh_token: "old-refresh",
      access_expires_at: 10.seconds.from_now,
      grants: [ "billing:invoice:read" ]
    )
    session.update_column(:grants_refreshed_at, 10.minutes.ago)
    timeout_seconds = 2.0
    deadline = Rafelo::Core::RequestDeadline.new(30)
    gateway = Rafelo::Core::AuthGateway.new(
      budget: Rafelo::Core::CallBudget.default(deadline: deadline),
      request_id: "request-1",
      trace_id: "trace-1"
    )
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    first = Thread.new do
      Rafelo::Core::SessionRefresher.new(
        session: session,
        gateway: gateway,
        timeout: timeout_seconds,
        wait: 5,
        deadline: deadline
      ).call
    end
    Timeout.timeout(5) { sleep 0.01 until mutex.synchronize { requests.any? } }
    second_session = Rafelo::Core::Session.find(session.id)

    expect do
      Rafelo::Core::SessionRefresher.new(
        session: second_session,
        gateway: gateway,
        timeout: timeout_seconds,
        wait: 0.001,
        deadline: Rafelo::Core::RequestDeadline.new(30)
      ).call
    end.to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("upstream.unavailable") }
    expect(mutex.synchronize { requests.length }).to eq(1)
    expect { first.value }.to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("upstream.timeout") }
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    expect(elapsed).to be < timeout_seconds
    expect(mutex.synchronize { requests.length }).to eq(1)
    expect(Rafelo::Core::Session.where(id: session.id).pick(:refreshing_since)).to be_nil
  ensure
    WebMock.disable_net_connect!
    first&.kill
    handler&.kill
    server&.close
  end
end
