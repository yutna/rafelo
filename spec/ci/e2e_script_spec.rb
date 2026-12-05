# frozen_string_literal: true

require "socket"
require "open3"
require "rails_helper"

RSpec.describe "script/ci/e2e" do
  let(:path) { File.expand_path("../../script/ci/e2e", __dir__) }

  # AUD-12: a second run must fail before it builds, truncates, or reaches a
  # stale server, so the message names the occupied port and the variable.
  it "fails before building when its port is already in use" do
    occupied = TCPServer.new("127.0.0.1", 0)
    port = occupied.addr[1]
    upstream_port = free_port

    out, err, status = Open3.capture3(
      { "E2E_PORT" => port.to_s, "E2E_UPSTREAM_PORT" => upstream_port.to_s },
      path
    )

    expect(status).not_to be_success
    expect(out).to be_empty
    expect(err).to include("port #{port} is already in use")
    expect(err).to include("E2E_PORT")
  ensure
    occupied&.close
  end

  it "fails before building when the upstream port is already in use" do
    port = free_port
    occupied = TCPServer.new("127.0.0.1", 0)
    upstream_port = occupied.addr[1]

    _out, err, status = Open3.capture3(
      { "E2E_PORT" => port.to_s, "E2E_UPSTREAM_PORT" => upstream_port.to_s },
      path
    )

    expect(status).not_to be_success
    expect(err).to include("port #{upstream_port} is already in use")
    expect(err).to include("E2E_UPSTREAM_PORT")
  ensure
    occupied&.close
  end

  def free_port
    server = TCPServer.new("127.0.0.1", 0)
    server.addr[1]
  ensure
    server&.close
  end
end
