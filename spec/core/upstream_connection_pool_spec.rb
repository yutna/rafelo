# frozen_string_literal: true

require "rails_helper"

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

  it "never lends one connection to two threads at once" do
    pool = described_class.new(size: 2) { Object.new }
    start = Queue.new
    lock = Mutex.new
    active = 0
    peak = 0

    threads = 10.times.map do
      Thread.new do
        start.pop
        pool.with(deadline: Rafelo::Core::RequestDeadline.new(5)) do
          lock.synchronize do
            active += 1
            peak = [ peak, active ].max
          end
          sleep 0.02
          lock.synchronize { active -= 1 }
        end
      end
    end
    10.times { start << true }
    threads.each(&:join)

    expect(peak).to eq(2)
  end

  it "times out when no connection is free before the deadline" do
    pool = described_class.new(size: 1) { :connection }

    pool.with(deadline: Rafelo::Core::RequestDeadline.new(1)) do
      expect { pool.with(deadline: Rafelo::Core::RequestDeadline.new(0.02)) { :never } }
        .to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("upstream.timeout") }
    end
  end
end
