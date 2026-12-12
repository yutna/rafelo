# frozen_string_literal: true

require "rails_helper"
require "set"
require "socket"
require "timeout"

# A loopback HTTP server that keeps a connection open for another request and
# accepts a new connection when a pool discards a dirty one. `/download`
# promises a body larger than one socket buffer and sends it in two writes, so
# the client is mid-body when its callback stops reading.
class PoolFixtureServer
  DOWNLOAD_BODY = ("A" * 16_384 + "B" * 114_688).freeze
  ORDINARY_BODY = '{"owner":"viewer-b"}'.freeze

  attr_reader :url

  def initialize
    @server = TCPServer.new("127.0.0.1", 0)
    @url = "http://127.0.0.1:#{@server.addr[1]}"
    @accepts = 0
    @thread = Thread.new { accept_loop }
    @thread.report_on_exception = false
  end

  def accepts
    @accepts
  end

  def close
    @thread.kill
    @server.close
  rescue IOError
    nil
  end

  private

  def accept_loop
    loop do
      socket = @server.accept
      @accepts += 1
      Thread.new(socket) { |client| serve(client) }
    end
  rescue IOError, Errno::EBADF
    nil
  end

  def serve(socket)
    loop do
      request = socket.gets
      break unless request

      path = request.split[1]
      while (line = socket.gets) && line != "\r\n"
        nil
      end
      respond(socket, path)
    end
  rescue IOError, Errno::EPIPE, Errno::ECONNRESET
    nil
  ensure
    socket.close
  end

  def respond(socket, path)
    if path == "/download"
      socket.write("HTTP/1.1 200 OK\r\nContent-Length: #{DOWNLOAD_BODY.bytesize}\r\nConnection: keep-alive\r\n\r\n")
      socket.write(DOWNLOAD_BODY[0, 16_384])
      socket.flush
      sleep 0.2
      socket.write(DOWNLOAD_BODY[16_384..])
    else
      socket.write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: #{ORDINARY_BODY.bytesize}\r\nConnection: keep-alive\r\n\r\n#{ORDINARY_BODY}")
    end
    socket.flush
  end
end

RSpec.describe Rafelo::Core::UpstreamConnectionPool do
  def config(max_concurrent_calls: 8, base_url: "http://pool.test")
    Rafelo::Core::UpstreamConfig.new(
      base_url: base_url,
      open_timeout: 1,
      read_timeout: 2,
      write_timeout: 2,
      max_concurrent_calls: max_concurrent_calls,
      max_response_bytes: 1024,
      retry_budget: 0.1,
      idempotency_keys: false,
      service_token_gateways: [],
      breaker: { failure_threshold: 5, cool_off: 1 }
    )
  end

  def pool_for(name, settings = config)
    described_class.for(name, settings) { Object.new }
  end

  it "keeps one pool per named upstream and configuration" do
    first = pool_for(:pool_api)

    expect(pool_for(:pool_api)).to be(first)
    expect(pool_for(:pool_other)).not_to be(first)
    expect(pool_for(:pool_api, config(base_url: "http://other.test"))).not_to be(first)
  end

  it "sizes the pool from the process capacity and the bulkhead" do
    capacity = Rails.application.config.x.puma_threads +
               Rails.application.config.x.executor.size +
               Rails.application.config.x.downloads.max_concurrent

    expect(pool_for(:pool_large, config(max_concurrent_calls: 8)).size).to eq([ capacity, 8 ].min)
    expect(pool_for(:pool_small, config(max_concurrent_calls: 1)).size).to eq(1)
  end

  it "reuses a borrowed connection after the call returns" do
    pool = described_class.new(size: 1) { Object.new }
    deadline = Rafelo::Core::RequestDeadline.new(1)

    first = pool.with(deadline: deadline) { |connection| connection }
    second = pool.with(deadline: deadline) { |connection| connection }

    expect(first).to be(second)
  end

  it "records a pool wait on the upstream's metrics" do
    Rafelo::Core::Metrics.reset!
    pool = described_class.new(size: 1, name: :pool_api) { :connection }

    holder = Thread.new do
      pool.with(deadline: Rafelo::Core::RequestDeadline.new(1)) { sleep 0.05 }
    end
    sleep 0.01
    pool.with(deadline: Rafelo::Core::RequestDeadline.new(1)) { :connection }
    holder.join

    snapshot = Rafelo::Core::Metrics.snapshot
    labels = { upstream: "pool_api" }
    histogram = snapshot.upstream_pool_waits[labels]
    expect(histogram[:count]).to eq(1)
    expect(histogram[:sum]).to be_positive
    expect(histogram[:buckets][Float::INFINITY]).to eq(1)
  end

  # Borrow from the pool with every borrower held inside its block until all
  # are active; a connection object held by two active borrowers fails the
  # proof. The borrower count must fit the pool's slots.
  def concurrent_borrows(pool, count)
    start = Queue.new
    entered = Queue.new
    release = Queue.new
    lock = Mutex.new
    active = Set.new
    overlaps = []

    threads = count.times.map do
      Thread.new do
        start.pop
        pool.with(deadline: Rafelo::Core::RequestDeadline.new(5)) do |connection|
          object_id = connection.object_id
          lock.synchronize { overlaps << object_id unless active.add?(object_id) }
          entered << true
          release.pop
          lock.synchronize { active.delete(object_id) }
        end
      end
    end

    count.times { start << true }
    count.times { entered.pop }
    count.times { release << true }
    threads.each(&:value)

    return if overlaps.empty?

    raise "one connection lent to two borrowers: #{overlaps.uniq.inspect}"
  end

  it "never lends one connection to two threads at once" do
    pool = described_class.new(size: 2) { Object.new }

    expect { concurrent_borrows(pool, 2) }.not_to raise_error
  end

  it "fails the proof when the factory returns one connection for every slot" do
    shared = Object.new
    pool = described_class.new(size: 2) { shared }

    expect { concurrent_borrows(pool, 2) }
      .to raise_error(/one connection lent to two borrowers/)
  end

  it "fails the proof after a double release" do
    pool = described_class.new(size: 1) { Object.new }
    connection = pool.send(:borrow, Rafelo::Core::RequestDeadline.new(5)).first
    pool.send(:release, connection)
    pool.send(:release, connection)

    expect { concurrent_borrows(pool, 2) }
      .to raise_error(/one connection lent to two borrowers/)
  end

  it "times out when no connection is free before the deadline" do
    pool = described_class.new(size: 1) { :connection }

    pool.with(deadline: Rafelo::Core::RequestDeadline.new(1)) do
      expect { pool.with(deadline: Rafelo::Core::RequestDeadline.new(0.02)) { :never } }
        .to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("upstream.timeout") }
    end
  end

  describe "a call that does not finish normally" do
    before do
      WebMock.allow_net_connect!
      @upstream = PoolFixtureServer.new
    end

    after do
      @upstream&.close
      WebMock.disable_net_connect!
    end

    def build_client(name)
      config = Rafelo::Core::UpstreamConfig.new(
        base_url: @upstream.url,
        open_timeout: 1,
        read_timeout: 2,
        write_timeout: 1,
        max_concurrent_calls: 1,
        max_response_bytes: 1_048_576,
        retry_budget: 0,
        idempotency_keys: false,
        service_token_gateways: [],
        breaker: { failure_threshold: 100, cool_off: 1 }
      )
      Rafelo::Core::UpstreamClient.new(
        name: name,
        config: config,
        token_provider: Struct.new(:token, :service?).new("secret", false),
        deadline: Rafelo::Core::RequestDeadline.new(2)
      )
    end

    def expect_own_response(client)
      response = client.get("orders/1")
      expect(response.status).to eq(200)
      expect(response.body).to eq(PoolFixtureServer::ORDINARY_BODY)

      pool = client.instance_variable_get(:@connection_pool)
      expect(pool.instance_variable_get(:@available).length).to eq(1)
    end

    it "hands a completed call's connection back for reuse" do
      client = build_client(:pool_desync_completed)
      chunks = []
      client.stream(:get, "download") { |chunk| chunks << chunk }

      expect(chunks.join).to eq(PoolFixtureServer::DOWNLOAD_BODY)
      expect_own_response(client)
      expect(@upstream.accepts).to eq(1)
    end

    it "closes and replaces a connection after a throw out of on_data" do
      client = build_client(:pool_desync_throw)
      thrown = catch(:stalled) do
        client.stream(:get, "download") { |_chunk| throw :stalled, true }
        false
      end

      expect(thrown).to be(true)
      expect_own_response(client)
      expect(@upstream.accepts).to eq(2)
    end

    it "closes and replaces a connection after the streaming thread is killed" do
      client = build_client(:pool_desync_kill)
      started = Queue.new
      streaming = Thread.new do
        client.stream(:get, "download") do |_chunk|
          started << true
          sleep 5
        end
      end
      Timeout.timeout(2) { started.pop }
      streaming.kill
      streaming.join

      expect_own_response(client)
      expect(@upstream.accepts).to eq(2)
    end

    it "closes and replaces a connection after an exception out of on_data" do
      client = build_client(:pool_desync_exception)
      expect { client.stream(:get, "download") { |_chunk| raise "stop reading" } }
        .to raise_error(RuntimeError, "stop reading")

      expect_own_response(client)
      expect(@upstream.accepts).to eq(2)
    end
  end
end
