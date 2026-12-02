# frozen_string_literal: true

require "socket"

# A one-connection fixture HTTP server for specs whose client aborts mid-body.
# After the client hangs up, the fixture's next write raises EPIPE or
# ECONNRESET; the hang-up is the behaviour under test, so it must not fail the
# example. Any other exception is re-raised.
module FixtureHttpServer
  HANG_UP = [ Errno::EPIPE, Errno::ECONNRESET, IOError ].freeze

  # Starts a server on a free loopback port, accepts one connection, reads the
  # first request, and yields the socket to the block in the server thread.
  # Returns [server, thread, url]; the caller closes and kills in an ensure.
  def fixture_http_server(&handler)
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    thread = Thread.new do
      socket = server.accept
      socket.readpartial(4096)
      handler.call(socket)
    rescue *HANG_UP
      nil
    ensure
      socket&.close
      server.close
    end
    thread.report_on_exception = false
    [ server, thread, "http://127.0.0.1:#{port}" ]
  end
end

RSpec.configure do |config|
  config.include FixtureHttpServer
end
