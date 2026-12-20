require "rails_helper"

RSpec.describe Rafelo::Core::Metrics do
  before { described_class.reset! }

  it "snapshots the in-memory counters under the mutex" do
    described_class.record_request(controller: "HomeController", action: "show", status: 200, seconds: 0.05)
    described_class.record_upstream("api", 0.2, gateway: "OrdersGateway")
    described_class.record_error("resource.not_found")
    described_class.increment("rafelo_jobs_enqueued_total", { job: "Job" })
    described_class.circuit_state("api", "OrdersGateway", "red")

    snapshot = described_class.snapshot

    described_class.record_request(controller: "HomeController", action: "show", status: 200, seconds: 0.1)
    described_class.record_error("resource.not_found")

    error = [ "rafelo_errors_total", { code: "resource.not_found" } ]
    expect(snapshot.requests.values.sum).to eq(1)
    expect(snapshot.counters[error]).to eq(1)
    expect(snapshot.upstream_calls.values.sum).to eq(1)
    expect(snapshot.circuits[[ "api", "OrdersGateway" ]]).to eq("red")
    expect(described_class.snapshot.requests.values.sum).to eq(2)
    expect(described_class.snapshot.counters[error]).to eq(2)
  end

  it "renders a snapshot without the live state or the health queries" do
    described_class.record_request(controller: "HomeController", action: "show", status: 200, seconds: 0.05)
    described_class.record_upstream("api", 0.2, gateway: "OrdersGateway")
    described_class.record_error("resource.not_found")
    described_class.increment("rafelo_jobs_enqueued_total", { job: "Job" })
    described_class.circuit_state("api", "OrdersGateway", "red")

    lines = described_class::Renderer.new(described_class.snapshot).lines

    expect(lines).to include(
      'rafelo_requests_total{controller="HomeController",action="show",status="200"} 1'
    )
    expect(lines).to include('rafelo_upstream_calls_total{upstream="api",gateway="OrdersGateway"} 1')
    expect(lines).to include('rafelo_errors_total{code="resource.not_found"} 1')
    expect(lines).to include('rafelo_jobs_enqueued_total{job="Job"} 1')
    expect(lines).to include('rafelo_circuit_state{upstream="api",gateway="OrdersGateway",state="red"} 1')
    expect(lines.join("\n")).not_to include("rafelo_process_info")
    expect(lines.join("\n")).not_to include("rafelo_db_pool_size")
    expect(lines.join("\n")).not_to include("rafelo_jobs_ready")
    expect(lines.join("\n")).not_to include("rafelo_db_dead_tuple_ratio")
  end

  it "records the real duration of an instrumented request from the event's timing" do
    described_class.install!

    ActiveSupport::Notifications.instrument(
      "process_action.action_controller",
      controller: "ReportsController",
      action: "slow",
      status: 200
    ) { sleep 0.07 }

    labels = { controller: "ReportsController", action: "slow", status: "200" }
    data = described_class.snapshot.durations.fetch(labels)

    expect(data[:requests]).to eq(1)
    expect(data[:sum]).to be > 0.05
    expect(data[:buckets][0.05]).to eq(0)
    expect(data[:buckets][0.25]).to eq(1)
  end

  it "renders a pool wait as a histogram, separate from upstream faults" do
    described_class.upstream_pool_wait("api", 0.25)
    described_class.database_pool_wait(0.003)

    lines = described_class::Renderer.new(described_class.snapshot).lines

    expect(lines).to include('rafelo_upstream_pool_wait_seconds_count{upstream="api"} 1')
    expect(lines).to include('rafelo_upstream_pool_wait_seconds_sum{upstream="api"} 0.25')
    expect(lines).to include('rafelo_upstream_pool_wait_seconds_bucket{upstream="api",le="0.1"} 0')
    expect(lines).to include('rafelo_upstream_pool_wait_seconds_bucket{upstream="api",le="0.5"} 1')
    expect(lines).to include('rafelo_upstream_pool_wait_seconds_bucket{upstream="api",le="+Inf"} 1')
    expect(lines).to include("rafelo_db_pool_checkout_seconds_count 1")
    expect(lines).to include("rafelo_db_pool_checkout_seconds_sum 0.003")
    expect(lines).to include('rafelo_db_pool_checkout_seconds_bucket{le="0.005"} 1')
    expect(lines).to include('rafelo_db_pool_checkout_seconds_bucket{le="+Inf"} 1')
  end

  it "keeps the report allow-list in the reporting boundary" do
    expect(Rafelo::Core::ReportingService::ALLOWED_KEYS).to contain_exactly(
      "code", "request_id", "trace_id", "release", "partition", "database_role", "rows",
      "message", "stack", "page", "path", "host", "pid", "role"
    )
    expect(Rafelo::Core::ErrorReporter.const_defined?(:CONTEXT_KEYS, false)).to be(false)
    expect(Rafelo::Core::ErrorReporter.const_defined?(:CLIENT_KEYS, false)).to be(false)
  end
end
