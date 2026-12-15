require "rails_helper"

RSpec.describe Rafelo::Core::Executor do
  it "runs work off the caller thread and shuts down" do
    executor = described_class.new(2)
    queue = Queue.new
    executor.post { queue << "done" }

    expect(queue.pop).to eq("done")
  ensure
    executor&.shutdown
  end

  it "keeps one process pool sized from typed configuration" do
    expect(described_class.default).to be(described_class.default)
    expect(described_class.default.size).to eq(Rails.application.config.x.executor.size)
  end

  it "returns results in task order" do
    executor = described_class.new(2)
    tasks = [ ->(_context) { sleep 0.05; "first" }, ->(_context) { "second" } ]

    expect(executor.run(tasks, deadline: Rafelo::Core::RequestDeadline.new(2), context: {})).to eq([ "first", "second" ])
  ensure
    executor&.shutdown
  end

  it "wraps each task in Rails.application.executor.wrap and passes the context in" do
    executor = described_class.new(2)
    allow(Rails.application.executor).to receive(:wrap).and_call_original
    tasks = [ ->(context) { context.fetch(:request_id) }, ->(context) { context.fetch(:trace_id) } ]

    results = executor.run(
      tasks,
      deadline: Rafelo::Core::RequestDeadline.new(2),
      context: { request_id: "passed-request", trace_id: "passed-trace" }
    )

    expect(results).to eq([ "passed-request", "passed-trace" ])
    expect(Rails.application.executor).to have_received(:wrap).twice
  ensure
    executor&.shutdown
  end

  it "also accepts zero-arity tasks" do
    executor = described_class.new(1)

    expect(executor.run([ -> { "plain" } ], deadline: Rafelo::Core::RequestDeadline.new(1), context: {})).to eq([ "plain" ])
    expect { executor.run([ -> { "x" } ], deadline: Rafelo::Core::RequestDeadline.new(1)) }
      .to raise_error(ArgumentError)
  ensure
    executor&.shutdown
  end

  it "stops a running task at the deadline with upstream.timeout" do
    executor = described_class.new(1)
    started = Queue.new
    release = Queue.new
    slow = -> { started << true; release.pop }

    expect do
      executor.run([ slow, ->(_context) { "second" } ], deadline: Rafelo::Core::RequestDeadline.new(0.1), context: {})
    end.to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("upstream.timeout") }
    expect(started.pop(timeout: 1)).to be(true)
  ensure
    release << true
    executor&.shutdown
  end

  it "raises a task error to the caller" do
    executor = described_class.new(1)

    expect do
      executor.run([ ->(_context) { raise "boom" } ], deadline: Rafelo::Core::RequestDeadline.new(1), context: {})
    end.to raise_error(RuntimeError, "boom")
  ensure
    executor&.shutdown
  end

  it "waits for a busy pool only until the deadline" do
    executor = described_class.new(1)
    started = Queue.new
    release = Queue.new
    executor.post { started << true; release.pop }
    expect(started.pop(timeout: 1)).to be(true)

    expect do
      executor.run([ ->(_context) { "queued" } ], deadline: Rafelo::Core::RequestDeadline.new(0.05), context: {})
    end.to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("upstream.timeout") }
  ensure
    release << true
    executor&.shutdown
  end

  it "leaves no database connection checked out after a task" do
    executor = described_class.new(2)
    pool = ActiveRecord::Base.connection_pool
    baseline = pool.stat[:busy]
    tasks = [
      ->(_context) { ActiveRecord::Base.connection.select_value("SELECT 1") },
      ->(_context) { ActiveRecord::Base.connection.select_value("SELECT 2") }
    ]

    expect(executor.run(tasks, deadline: Rafelo::Core::RequestDeadline.new(5), context: {})).to eq([ 1, 2 ])
    expect(pool.stat[:busy]).to eq(baseline)
  ensure
    executor&.shutdown
  end

  it "waits inside permit_concurrent_loads in development" do
    executor = described_class.new(1)
    allow(Rails.env).to receive(:development?).and_return(true)
    allow(ActiveSupport::Dependencies.interlock).to receive(:permit_concurrent_loads).and_call_original

    expect(executor.run([ ->(_context) { "ok" } ], deadline: Rafelo::Core::RequestDeadline.new(1), context: {})).to eq([ "ok" ])
    expect(ActiveSupport::Dependencies.interlock).to have_received(:permit_concurrent_loads).at_least(:once)
  ensure
    executor&.shutdown
  end
end
