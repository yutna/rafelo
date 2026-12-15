# frozen_string_literal: true

require "json"

root = File.expand_path("../..", __dir__)
require File.join(root, "engines/core/app/models/rafelo/core/fake_upstream_app") unless defined?(Rafelo::Core::FakeUpstreamApp)

# EU6: when example_orders is present, its stateful handlers answer GET /orders
# and GET/PATCH /orders/order-1 before the recorded fixtures, and POST /__reset
# and POST /__conflict act on that state. When it is deleted, the fake still
# starts and serves everything else. The recorded-fixture behaviour is the
# shared FakeUpstreamApp (EU2-EU5).
class E2EUpstream
  def initialize(root)
    upstream = ENV.fetch("E2E_STATEFUL_UPSTREAM", "api")
    upstreams = ENV.fetch("E2E_UPSTREAMS", upstream).split
    @upstream = upstream
    @orders_fixtures = File.join(root, "engines", "example_orders", "spec", "fixtures", "upstream", "api", "orders")
    @fixture = Rafelo::Core::FakeUpstreamApp.new(
      root: root, upstream: upstream, upstreams: upstreams, out: $stdout
    )
    @mutex = Mutex.new
    @orders = Dir.exist?(@orders_fixtures) && upstream == "api"
    reset! if @orders
  end

  def call(env)
    request = Rack::Request.new(env)
    path = request.path_info

    case
    when request.get? && path == "/__health"
      @fixture.call(env)
    when request.post? && path == "/__reset"
      reset!
      json(200, { reset: true })
    when request.post? && path == "/__conflict"
      arm_conflict!
      json(200, { conflict: true })
    when @orders && request.get? && path == "/orders"
      json(200, index_payload(request))
    when @orders && request.get? && path == "/orders/order-1"
      show_payload
    when @orders && request.patch? && path == "/orders/order-1"
      patch_order(request)
    else
      @fixture.call(env)
    end
  rescue JSON::ParserError
    json(400, { error: { code: "bad_request" } })
  end

  private

  def reset!
    return unless @orders

    data = read_json(File.join(@orders_fixtures, "show.json")).fetch("data")
    @mutex.synchronize do
      @version = data.fetch("version")
      @status = data.fetch("status")
      @customer_name = data.dig("customer", "name")
      @conflict_armed = false
    end
  end

  def arm_conflict!
    @mutex.synchronize { @conflict_armed = true }
  end

  def index_payload(request)
    payload = read_json(File.join(@orders_fixtures, "index.json"))
    items = payload.fetch("items")
    status = request.params["status"]
    items = items.select { |item| item["status"] == status } if status && !status.empty?
    page = [ request.params["page"].to_i, 1 ].max

    @mutex.synchronize do
      items = items.map do |item|
        next item unless item["id"] == "order-1"

        item.merge("status" => @status, "version" => @version,
                   "customer" => item.fetch("customer").merge("name" => @customer_name))
      end
      per_page = request.params["per_page"].to_i
      per_page = 25 unless per_page.positive?
      total = items.length
      items = items.slice((page - 1) * per_page, per_page) || []
      payload.merge(
        "items" => items,
        "pagination" => { "total" => total, "page" => page, "per_page" => per_page }
      )
    end
  end

  def show_payload
    @mutex.synchronize { json(200, show_body) }
  end

  def show_body
    data = read_json(File.join(@orders_fixtures, "show.json")).fetch("data")
    { data: data.merge(
      "status" => @status,
      "version" => @version,
      "customer" => data.fetch("customer").merge("name" => @customer_name)
    ) }
  end

  def patch_order(request)
    body = JSON.parse(request.body.read)
    @mutex.synchronize do
      if_match = request.env["HTTP_IF_MATCH"].to_s
      return conflict if @conflict_armed && if_match == @version.to_s
      return conflict unless if_match == @version.to_s

      @version += 1
      @status = body["status"] if %w[open paid cancelled].include?(body["status"])
      @customer_name = body["customer_name"] if body["customer_name"].is_a?(String) && !body["customer_name"].empty?
      json(200, show_body)
    end
  end

  def conflict
    @conflict_armed = false
    @version += 1
    json(409, { error: { code: "resource.conflict" } })
  end

  def read_json(path)
    JSON.parse(File.read(path))
  end

  def json(status, payload)
    body = JSON.generate(payload)
    [ status, { "content-type" => "application/json", "content-length" => body.bytesize.to_s }, [ body ] ]
  end
end

run E2EUpstream.new(root)
