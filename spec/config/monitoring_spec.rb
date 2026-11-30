# frozen_string_literal: true

require "rails_helper"
require "json"
require "yaml"

RSpec.describe "Monitoring definitions" do
  def monitoring(path)
    Rails.root.join("config/monitoring", path)
  end

  def alerts
    YAML.safe_load_file(monitoring("alerts.yml"), aliases: true)
      .fetch("groups")
      .flat_map { |group| group.fetch("rules") }
  end

  def dashboard
    JSON.parse(File.read(monitoring("dashboard.json")))
  end

  def runbook
    Rails.root.join("docs/operations/monitoring.md").read
  end

  def slug(heading)
    heading.downcase.gsub(/[^a-z0-9 -]/, "").tr(" ", "-")
  end

  def runbook_anchors
    runbook.scan(/^### (.+)$/).flatten.map { |heading| slug(heading) }
  end

  def populate_metrics
    metrics = Rafelo::Core::Metrics
    metrics.record_request(controller: "HomeController", action: "show", status: 200, seconds: 0.05)
    metrics.record_upstream("api", 0.2, gateway: "OrdersGateway")
    metrics.upstream_pool_wait("api", 0.02)
    metrics.database_pool_wait(0.02)
    metrics.record_upstream_error("api", "upstream.timeout", gateway: "OrdersGateway")
    metrics.circuit_state("api", "OrdersGateway", "green")
    metrics.circuit_open("api", "OrdersGateway")
    metrics.bulkhead_refused("api")
    metrics.csp_report(directive: "script-src", blocked_origin: "inline")
    metrics.record_error("resource.not_found")
    metrics.token_refresh(success: true)
    metrics.token_refresh(success: false)
    metrics.grants_dropped(1)
    metrics.increment("rafelo_jobs_enqueued_total", { job: "Job" })
    metrics.increment("rafelo_jobs_failed_total", { job: "Job" })
  end

  def emitted_names
    Rafelo::Core::Metrics.text.scan(/\brafelo_[a-z0-9_]+/).uniq
  end

  # A histogram family is on the dashboard when the family name appears; the
  # panel may use only the bucket series (histogram_quantile does).
  def dashboard_has?(text, name)
    family = name.sub(/_(bucket|count|sum)\z/, "")
    text.include?(family)
  end

  before { Rafelo::Core::Metrics.reset! }

  it "ships every alert with a severity, a summary, a duration, and a runbook anchor" do
    expect(alerts).not_to be_empty

    alerts.each do |rule|
      expect(rule["alert"]).to match(/\ARafelo[A-Z]/)
      expect(rule["expr"]).to be_a(String)
      expect(rule["expr"]).not_to be_empty
      expect(rule["for"]).to match(/\A\d+[smhd]\z/)
      expect(%w[page ticket]).to include(rule.dig("labels", "severity"))
      expect(rule.dig("annotations", "summary")).to be_a(String)
      anchor = rule.dig("annotations", "runbook").split("#").last
      expect(runbook_anchors).to include(anchor), "#{rule["alert"]} names #{anchor}"
    end
  end

  it "names only series the app emits in its alerts" do
    populate_metrics
    names = emitted_names
    referenced = alerts.flat_map { |rule| rule["expr"].scan(/\brafelo_[a-z0-9_]+/) }.uniq

    expect(referenced).not_to be_empty
    expect(referenced - names).to be_empty
  end

  it "ships a dashboard whose panels name their series" do
    panels = dashboard.fetch("panels")
    expect(panels).not_to be_empty

    panels.each do |panel|
      expect(panel["targets"]).not_to be_empty, panel["title"]
      panel["targets"].each do |target|
        expect(target["expr"]).to be_a(String), panel["title"]
        expect(target["refId"]).to match(/\A[A-Z]\z/), panel["title"]
      end
    end
  end

  it "names only series the app emits in its dashboard" do
    populate_metrics
    names = emitted_names
    text = File.read(monitoring("dashboard.json"))
    referenced = text.scan(/\brafelo_[a-z0-9_]+/).uniq

    expect(referenced - names).to be_empty
  end

  it "puts every series the app emits on the dashboard" do
    populate_metrics
    text = File.read(monitoring("dashboard.json"))

    missing = emitted_names.reject { |name| dashboard_has?(text, name) }
    expect(missing).to be_empty
  end

  def targets
    YAML.safe_load_file(monitoring("targets.yml"), aliases: true)
  end

  it "uses every stated target in the matching expression" do
    expressions = alerts.to_h { |rule| [ rule["alert"], rule["expr"] ] }

    expect(expressions.fetch("RafeloRequestP95Latency"))
      .to include("> #{targets.fetch("latency_p95_seconds")}")
    expect(expressions.fetch("RafeloUpstreamErrorRatio"))
      .to include("> #{targets.fetch("upstream_error_ratio")}")
    expect(expressions.fetch("RafeloTokenRefreshFailures"))
      .to include("> #{targets.fetch("token_refresh_failure_ratio")}")
    expect(expressions.fetch("RafeloUpstreamPoolWait"))
      .to include("> #{targets.fetch("pool_wait_p95_seconds")}")
    expect(expressions.fetch("RafeloDatabasePoolWait"))
      .to include("> #{targets.fetch("pool_wait_p95_seconds")}")
    expect(expressions.fetch("RafeloJobBacklog"))
      .to include("> #{targets.fetch("job_ready_count")}")
    expect(expressions.fetch("RafeloJobBacklog"))
      .to include("> #{targets.fetch("job_ready_latency_seconds")}")
    expect(expressions.fetch("RafeloDeadTupleRatio"))
      .to include("> #{targets.fetch("dead_tuple_ratio")}")
    expect(expressions.fetch("RafeloDeadTupleRatio"))
      .to include("> #{targets.fetch("table_dead_tuples_floor")}")
    expect(expressions.fetch("RafeloHotUpdateRatio"))
      .to include("< #{targets.fetch("hot_update_ratio")}")
    expect(expressions.fetch("RafeloHotUpdateRatio"))
      .to include("> #{targets.fetch("table_updates_floor")}")
  end

  it "states the p95 target in the runbook" do
    expect(runbook).to include("#{(targets.fetch("latency_p95_seconds") * 1000).round} ms")
    expect(runbook).to include("#{(targets.fetch("upstream_error_ratio") * 100).round}%")
  end
end
