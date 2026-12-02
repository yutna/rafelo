require "rails_helper"
require "socket"
require "timeout"

RSpec.describe FixtureHttpServer do
  def connect(url)
    uri = URI(url)
    socket = TCPSocket.new(uri.host, uri.port)
    socket.write("GET / HTTP/1.1\r\nHost: fixture\r\n\r\n")
    socket
  end

  it "ignores the peer hanging up while the fixture writes" do
    server, thread, url = fixture_http_server { raise Errno::ECONNRESET }
    client = connect(url)

    expect { thread.join(2) }.not_to raise_error
  ensure
    client&.close
    thread&.kill
    server&.close
  end

  it "re-raises any other fixture error" do
    server, thread, url = fixture_http_server { raise "fixture boom" }
    client = connect(url)

    expect { thread.join(2) }.to raise_error(RuntimeError, "fixture boom")
  ensure
    client&.close
    thread&.kill
    server&.close
  end
end
