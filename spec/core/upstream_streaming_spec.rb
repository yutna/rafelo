require "rails_helper"
require "timeout"

RSpec.describe "Upstream streaming limits" do
  let(:token) { Struct.new(:token, :service?).new("secret", false) }

  def with_server(handler)
    server, thread, url = fixture_http_server(&handler)
    yield url
  ensure
    thread&.join(2)
    server&.close
  end

  def config(port_url, max_bytes: 100, read_timeout: 2)
    Rafelo::Core::UpstreamConfig.new(
      base_url: port_url,
      open_timeout: 1,
      read_timeout: read_timeout,
      write_timeout: 1,
      max_concurrent_calls: 2,
      max_response_bytes: max_bytes,
      retry_budget: 0,
      idempotency_keys: false,
      service_token_gateways: [],
      breaker: { failure_threshold: 100, cool_off: 1 }
    )
  end

  it "aborts a chunked body above the byte cap" do
    WebMock.allow_net_connect!
    with_server(->(socket) do
      socket.write("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n")
      10.times { socket.write("20\r\n#{'x' * 32}\r\n") }
      socket.write("0\r\n\r\n")
    end) do |url|
      client = Rafelo::Core::UpstreamClient.new(name: :stream_cap, config: config(url, max_bytes: 50), token_provider: token)

      expect { client.get("invoices") }.to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("unexpected") }
    end
  ensure
    WebMock.disable_net_connect!
  end

  it "aborts a trickling status line at the deadline" do
    WebMock.allow_net_connect!
    with_server(->(socket) do
      "HTTP/1.1 200 OK\r\n".each_char do |byte|
        socket.write(byte)
        socket.flush
        sleep 0.12
      end
      socket.write("Content-Length: 2\r\n\r\n{}")
    end) do |url|
      client = Rafelo::Core::UpstreamClient.new(
        name: :stream_status_head_deadline, config: config(url), token_provider: token,
        deadline: Rafelo::Core::RequestDeadline.new(0.15)
      )
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      expect { client.get("invoices") }.to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("upstream.timeout") }
      expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 0.8
    end
  ensure
    WebMock.disable_net_connect!
  end

  it "aborts a trickling response header at the deadline" do
    WebMock.allow_net_connect!
    with_server(->(socket) do
      socket.write("HTTP/1.1 200 OK\r\n")
      "X-Slow: trickling-header\r\n\r\n".each_char do |byte|
        socket.write(byte)
        socket.flush
        sleep 0.07
      end
      socket.write("Content-Length: 2\r\n\r\n{}")
    end) do |url|
      client = Rafelo::Core::UpstreamClient.new(
        name: :stream_header_head_deadline, config: config(url), token_provider: token,
        deadline: Rafelo::Core::RequestDeadline.new(0.15)
      )
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      expect { client.get("invoices") }.to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("upstream.timeout") }
      expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 0.8
    end
  ensure
    WebMock.disable_net_connect!
  end

  it "aborts a trickling body at the deadline" do
    WebMock.allow_net_connect!
    with_server(->(socket) do
      socket.write("HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\n")
      20.times do
        socket.write("x" * 5)
        sleep 0.02
      end
    end) do |url|
      client = Rafelo::Core::UpstreamClient.new(
        name: :stream_deadline, config: config(url), token_provider: token,
        deadline: Rafelo::Core::RequestDeadline.new(0.1)
      )

      expect { client.get("invoices") }.to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("upstream.timeout") }
    end
  ensure
    WebMock.disable_net_connect!
  end
end

RSpec.describe "Upstream connection reuse" do
  let(:token) { Struct.new(:token, :service?).new("secret", false) }

  it "reuses one persistent connection for sequential calls" do
    WebMock.allow_net_connect!
    accepts = 0
    response = "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: keep-alive\r\n\r\n{}"
    server, thread, url = fixture_http_server do |socket|
      accepts += 1
      socket.write(response)
      socket.readpartial(4096)
      socket.write(response)
      socket.close
    end
    config = Rafelo::Core::UpstreamConfig.new(
      base_url: url, open_timeout: 1, read_timeout: 2, write_timeout: 1,
      max_concurrent_calls: 2, max_response_bytes: 100, retry_budget: 0, idempotency_keys: false,
      service_token_gateways: [], breaker: { failure_threshold: 100, cool_off: 1 }
    )
    client = Rafelo::Core::UpstreamClient.new(name: :persistent, config: config, token_provider: token)

    Timeout.timeout(3) do
      2.times { expect(client.get("invoices").status).to eq(200) }
    end
    thread.join(2)

    expect(accepts).to eq(1)
  ensure
    thread&.kill
    server&.close
    WebMock.disable_net_connect!
  end

  it "discards the timed-out connection and releases the bulkhead slot" do
    WebMock.allow_net_connect!
    server = TCPServer.new("127.0.0.1", 0)
    url = "http://127.0.0.1:#{server.addr[1]}"
    accepts = 0
    thread = Thread.new do
      loop do
        socket = server.accept
        accepts += 1
        number = accepts
        begin
          socket.gets
          while (line = socket.gets) && line != "\r\n"
            nil
          end
          if number == 1
            socket.write("HTTP/1.1 200 OK\r\n")
            "X-Slow: trickling-header\r\n\r\n".each_char do |byte|
              socket.write(byte)
              socket.flush
              sleep 0.07
            end
            socket.write("{}")
          else
            socket.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}")
          end
        rescue IOError, Errno::EPIPE, Errno::ECONNRESET
          nil
        ensure
          socket.close
        end
      end
    rescue IOError, Errno::EBADF
      nil
    end
    thread.report_on_exception = false
    settings = Rafelo::Core::UpstreamConfig.new(
      base_url: url, open_timeout: 1, read_timeout: 2, write_timeout: 1,
      max_concurrent_calls: 1, max_response_bytes: 100, retry_budget: 0, idempotency_keys: false,
      service_token_gateways: [], breaker: { failure_threshold: 100, cool_off: 1 }
    )
    first = Rafelo::Core::UpstreamClient.new(
      name: :head_deadline_pool, config: settings, token_provider: token,
      deadline: Rafelo::Core::RequestDeadline.new(0.15)
    )
    pool = first.instance_variable_get(:@connection_pool)
    original = pool.instance_variable_get(:@available).first

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    expect { first.get("invoices") }
      .to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("upstream.timeout") }
    expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).to be < 0.8
    expect(pool.instance_variable_get(:@available).first).not_to be(original)

    second = Rafelo::Core::UpstreamClient.new(
      name: :head_deadline_pool, config: settings, token_provider: token,
      deadline: Rafelo::Core::RequestDeadline.new(2)
    )
    expect(second.get("invoices").status).to eq(200)
    expect(accepts).to eq(2)
  ensure
    thread&.kill
    server&.close
    WebMock.disable_net_connect!
  end
end
