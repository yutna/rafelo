require "rails_helper"

RSpec.describe Rafelo::Core::DownloadController do
  # A deadline the example controls, so a stalled producer or consumer never
  # depends on a sleep racing a real clock (TS-01, TS-10).
  def fake_deadline(remaining = 1.0)
    Class.new do
      attr_accessor :remaining

      def initialize(remaining)
        @remaining = remaining
      end

      def expire!
        @remaining = 0.0
      end

      def expired?
        @remaining.zero?
      end
    end.new(remaining)
  end

  let(:permit) { Object.new }

  def build_controller(deadline)
    controller = described_class.new
    allow(controller).to receive(:pundit_policy_authorized?).and_return(true)
    allow(controller).to receive(:request_deadline).and_return(deadline)
    allow(Rafelo::Core::DownloadLimiter).to receive(:acquire).and_return(permit)
    allow(Rafelo::Core::DownloadLimiter).to receive(:release)
    allow(Rafelo::Core::AuditRecorder).to receive(:record)
    allow(controller).to receive(:response).and_return(double(headers: {}))
    Rafelo::Core::Current.request_id = "download-controller-spec"
    controller
  end

  def upstream_config(threshold: 1)
    Rafelo::Core::UpstreamConfig.new(
      base_url: "http://upstream.test",
      open_timeout: 1, read_timeout: 2, write_timeout: 1,
      max_concurrent_calls: 2, max_response_bytes: 1_000_000,
      retry_budget: 0, idempotency_keys: false,
      service_token_gateways: [], breaker: { failure_threshold: threshold, cool_off: 1 }
    )
  end

  after { Rafelo::Core::Current.reset }

  it "stops the producer at the deadline and releases the source when the consumer stalls" do
    deadline = fake_deadline
    controller = build_controller(deadline)
    released = Queue.new
    stream = Class.new do
      def initialize(deadline)
        @deadline = deadline
      end

      def write(_chunk)
        @deadline.expire!
      end
    end.new(deadline)
    allow(controller).to receive(:send_stream).and_yield(stream)
    source = lambda do |&block|
      loop { block.call("chunk") }
    ensure
      released << true
    end

    expect do
      controller.send(:send_download, filename: "report.txt", source: source)
    end.to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("upstream.timeout") }

    expect(released.pop(timeout: 2)).to eq(true)
  end

  it "fails the consumer as upstream.timeout when no chunk arrives before the deadline" do
    controller = build_controller(fake_deadline(0.0))
    allow(controller).to receive(:send_stream)
    source = ->(&_block) { }

    expect do
      controller.send(:send_download, filename: "report.txt", source: source)
    end.to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("upstream.timeout") }

    expect(controller).not_to have_received(:send_stream)
  end

  it "stops an upstream download when the consumer drains slower than the request deadline" do
    deadline = Rafelo::Core::RequestDeadline.new(0.3)
    controller = build_controller(deadline)
    token = Struct.new(:token, :service?).new("secret", false)
    client = Rafelo::Core::UpstreamClient.new(
      name: :slow_consumer_download, config: upstream_config, token_provider: token, deadline: deadline
    )
    env = Struct.new(:status, :response_headers).new(200, { "content-length" => (20 * 1024).to_s })
    connection = Object.new
    connection.define_singleton_method(:run_request) do |_method, _path, _body, _headers, &block|
      request = Struct.new(:options).new(Struct.new(:timeout, :open_timeout, :write_timeout, :on_data).new)
      block.call(request)
      20.times { request.options.on_data.call("x" * 1024, 1024, env) }
    end
    pool = Object.new
    pool.define_singleton_method(:with) { |deadline:, &block| block.call(connection) }
    client.instance_variable_set(:@connection_pool, pool)
    slow_stream = Class.new do
      def write(_chunk) = sleep 0.2
    end.new
    allow(controller).to receive(:send_stream).and_yield(slow_stream)
    source = ->(&block) { client.stream(:get, "chunks") { |chunk| block.call(chunk) } }
    breaker = client.instance_variable_get(:@breaker)

    expect do
      controller.send(:send_download, filename: "report.txt", source: source)
    end.to raise_error(Rafelo::Core::DownloadStalled)

    expect(breaker.color).to eq(:green)
  end

  it "keeps a delayed sink wake ahead of the deadline timer" do
    deadline = fake_deadline(0.05)
    controller = build_controller(deadline)
    token = Struct.new(:token, :service?).new("secret", false)
    client = Rafelo::Core::UpstreamClient.new(
      name: :delayed_sink_download, config: upstream_config, token_provider: token, deadline: deadline
    )
    env = Struct.new(:status, :response_headers).new(200, { "content-length" => "5" })
    connection = Object.new
    connection.define_singleton_method(:run_request) do |_method, _path, _body, _headers, &block|
      request = Struct.new(:options).new(Struct.new(:timeout, :open_timeout, :write_timeout, :on_data).new)
      block.call(request)
      request.options.on_data.call("hello", 5, env)
    end
    pool = Object.new
    pool.define_singleton_method(:with) { |deadline:, &block| block.call(connection) }
    client.instance_variable_set(:@connection_pool, pool)
    # Hold the producer's sink wait until the deadline timer fires (the wake
    # past the 50 ms grace). The main thread waits for the producer's delivery
    # instead of raising at the deadline and killing it before the timer runs.
    held = Queue.new
    allow(controller).to receive(:enqueue) { held.pop }
    delivered = Queue.new
    allow(controller).to receive(:deliver_error).and_wrap_original do |original, queue, deadline, error|
      original.call(queue, deadline, error)
      delivered << error
    end
    allow(controller).to receive(:wait_for_first_chunk) do
      error = delivered.pop(timeout: 2)
      raise(error || "producer delivered no error")
    end
    source = ->(&block) { client.stream(:get, "chunks") { |chunk| block.call(chunk) } }
    breaker = client.instance_variable_get(:@breaker)
    Rafelo::Core::Metrics.reset!

    expect do
      controller.send(:send_download, filename: "report.txt", source: source)
    end.to raise_error(Rafelo::Core::DownloadStalled)

    expect(breaker.color).to eq(:green)
    expect(Rafelo::Core::Metrics.snapshot.counters).not_to include(
      [ "rafelo_upstream_errors_total", { upstream: "delayed_sink_download", code: "upstream.timeout" } ]
    )
  end

  it "leaves a half-open circuit unchanged when the upstream sends no first byte" do
    started = Queue.new
    release = Queue.new
    # The controller deadline expires only after the producer is inside the
    # call: the fake connection signals `started` before it blocks, so the
    # stall itself never waits on the wall clock (TS-01).
    deadline = Class.new do
      def initialize(started) = @started = started

      def remaining
        @started.pop(timeout: 2)
        0.0
      end
    end.new(started)
    controller = build_controller(deadline)
    token = Struct.new(:token, :service?).new("secret", false)
    client = Rafelo::Core::UpstreamClient.new(
      name: :silent_upstream_download, config: upstream_config, token_provider: token,
      deadline: Class.new do
        def remaining = 5.0
        def expired? = false
      end.new
    )
    connection = Object.new
    connection.define_singleton_method(:run_request) do |_method, path, _body, _headers, &block|
      raise Rafelo::Core::ApplicationError.new("upstream.unavailable") if path == "fail"

      request = Struct.new(:options).new(Struct.new(:timeout, :open_timeout, :write_timeout, :on_data).new)
      block.call(request)
      started << true
      release.pop
    end
    pool = Object.new
    pool.define_singleton_method(:with) { |deadline:, &block| block.call(connection) }
    client.instance_variable_set(:@connection_pool, pool)
    source = ->(&block) { client.stream(:get, "silent") { |chunk| block.call(chunk) } }
    breaker = client.instance_variable_get(:@breaker)

    Rafelo::Core::Metrics.reset!
    expect do
      client.stream(:get, "fail") { }
    end.to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("upstream.unavailable") }
    sleep 1.1
    expect(breaker.color).to eq(:yellow)

    expect do
      controller.send(:send_download, filename: "report.txt", source: source)
    end.to raise_error(Rafelo::Core::DownloadStalled)

    # A recorded success would close the probe and a failure would reopen it;
    # both would change the colour (BE-05, BE-18).
    expect(breaker.color).to eq(:yellow)
    snapshot = Rafelo::Core::Metrics.snapshot
    expect(snapshot.upstream_calls[{ upstream: "silent_upstream_download" }]).to eq(2)
    expect(snapshot.counters[
      [ "rafelo_upstream_errors_total", { upstream: "silent_upstream_download", code: "upstream.unavailable" } ]
    ]).to eq(1)
    expect(snapshot.counters).not_to include(
      [ "rafelo_upstream_errors_total", { upstream: "silent_upstream_download", code: "upstream.timeout" } ]
    )
  end

  it "completes a steady stored-export stream past the request deadline" do
    controller = build_controller(fake_deadline(0.05))
    progress = Rafelo::Core::ProgressDeadline.new(idle_seconds: 0.2, max_seconds: 5)
    writes = []
    stream = Class.new do
      def initialize(writes)
        @writes = writes
      end

      def write(chunk)
        sleep 0.08
        @writes << chunk
      end
    end.new(writes)
    allow(controller).to receive(:send_stream).and_yield(stream)
    source = ->(&block) { 6.times { |index| block.call("chunk-#{index}") } }

    expect do
      controller.send(:send_download, filename: "report.csv", source: source, deadline: progress)
    end.not_to raise_error

    expect(writes.length).to eq(6)
  end

  it "stops a stored-export consumer that stops for longer than the idle limit" do
    controller = build_controller(Rafelo::Core::RequestDeadline.new(5))
    progress = Rafelo::Core::ProgressDeadline.new(idle_seconds: 0.1, max_seconds: 5)
    stream = Class.new do
      def write(_chunk) = sleep 0.25
    end.new
    allow(controller).to receive(:send_stream).and_yield(stream)
    source = ->(&block) { 3.times { block.call("chunk") } }

    expect do
      controller.send(:send_download, filename: "report.csv", source: source, deadline: progress)
    end.to raise_error(Rafelo::Core::DownloadStalled)
  end

  it "stops waiting for a stored export's first chunk after the idle limit" do
    controller = build_controller(Rafelo::Core::RequestDeadline.new(5))
    progress = Rafelo::Core::ProgressDeadline.new(idle_seconds: 0.05, max_seconds: 5)
    allow(controller).to receive(:send_stream)
    source = ->(&_block) { sleep 0.3 }

    expect do
      controller.send(:send_download, filename: "report.csv", source: source, deadline: progress)
    end.to raise_error(Rafelo::Core::DownloadStalled)

    expect(controller).not_to have_received(:send_stream)
  end

  it "ends a source with no chunks as a zero-byte success" do
    controller = build_controller(fake_deadline)
    stream = double("stream", write: nil)
    allow(controller).to receive(:send_stream).and_yield(stream)

    expect do
      controller.send(:send_download, filename: "empty.txt", source: ->(&_block) { })
    end.not_to raise_error

    expect(stream).not_to have_received(:write)
    expect(Rafelo::Core::AuditRecorder).to have_received(:record).with(
      hash_including(event: "download", outcome: "success", target: "empty.txt")
    )
  end

  it "hands an error over when the queue has room" do
    controller = build_controller(fake_deadline)
    queue = SizedQueue.new(1)
    error = RuntimeError.new("boom")

    controller.send(:deliver_error, queue, fake_deadline, error)

    expect(queue.pop).to eq([ :error, error ])
  end

  it "gives up on the handoff when the queue is full and the deadline passed" do
    controller = build_controller(fake_deadline)
    queue = SizedQueue.new(1)
    queue.push(:first)

    controller.send(:deliver_error, queue, fake_deadline(0.0), RuntimeError.new("boom"))

    expect(queue.size).to eq(1)
    expect(queue.pop).to eq(:first)
  end

  it "waits for room and then hands the error over" do
    controller = build_controller(fake_deadline)
    queue = SizedQueue.new(1)
    queue.push(:first)
    taken = Queue.new
    consumer = Thread.new do
      taken << queue.pop
      queue.pop
    end
    taken.pop(timeout: 2)
    error = RuntimeError.new("boom")

    controller.send(:deliver_error, queue, fake_deadline, error)

    # Bound the join first: a regression that stops the handoff leaves the
    # consumer blocked in its second pop, and an unbounded value call would
    # hang the suite instead of failing here (BE-18, TS-01).
    expect(consumer.join(2)).to be_truthy
    expect(consumer.value).to eq([ :error, error ])
  end

  # A real SizedQueue#push(obj, timeout:) returns nil when the wait expires.
  # The elapsed floor proves the example reached that wait instead of giving up
  # on the first full-queue ThreadError (BE-18, TS-01).
  it "gives up when the queue stays full for the whole wait" do
    deadline = fake_deadline(0.1)
    controller = build_controller(deadline)
    queue = SizedQueue.new(1)
    queue.push(:first)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    result = controller.send(:deliver_error, queue, deadline, RuntimeError.new("boom"))

    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    expect(result).to be_nil
    expect(queue.size).to eq(1)
    expect(queue.pop).to eq(:first)
    expect(elapsed).to be >= 0.05
  end

  it "swallows a ThreadError when the queue keeps refusing the handoff" do
    controller = build_controller(fake_deadline)
    queue = double("queue")
    allow(queue).to receive(:push).and_raise(ThreadError)

    result = controller.send(:deliver_error, queue, fake_deadline(1.0), RuntimeError.new("boom"))

    expect(result).to be_nil
    expect(queue).to have_received(:push).twice
  end

  it "hands a producer error over a queue the consumer has not drained yet" do
    controller = build_controller(fake_deadline)
    queue = SizedQueue.new(1)
    allow(SizedQueue).to receive(:new).with(8).and_return(queue)
    writes = []
    stream = Class.new do
      def initialize(writes)
        @writes = writes
      end

      def write(chunk)
        @writes << chunk
      end
    end.new(writes)
    allow(controller).to receive(:send_stream).and_yield(stream)
    error = RuntimeError.new("boom")
    source = lambda do |&block|
      block.call("first")
      raise error
    end

    expect do
      controller.send(:send_download, filename: "report.txt", source: source)
    end.to raise_error(error)

    expect(writes).to eq([ "first" ])
    expect(Rafelo::Core::AuditRecorder).to have_received(:record).with(
      hash_including(event: "download", outcome: "failure", target: "report.txt")
    )
  end
end

RSpec.describe Rafelo::Core::ExportFilesController do
  it "gives a stored export a progress deadline sized from downloads config" do
    export = Rafelo::Core::Export.create!(
      viewer_id: "7", status: "ready", filename: "report.csv", expires_at: 1.hour.from_now
    )
    export.file.attach(io: StringIO.new("a,b\n"), filename: "report.csv", content_type: "text/csv")
    controller = described_class.new
    controller.params = ActionController::Parameters.new(signed_id: export.signed_id(purpose: Rafelo::Core::Export::DOWNLOAD_PURPOSE))
    allow(controller).to receive(:authorize)
    captured = nil
    allow(controller).to receive(:send_download) { |**kwargs| captured = kwargs }

    controller.show

    deadline = captured.fetch(:deadline)
    idle = Rails.application.config.x.downloads.idle_timeout_seconds
    expect(deadline).to be_a(Rafelo::Core::ProgressDeadline)
    expect(deadline.idle_seconds).to eq(idle)
    expect(deadline.max_seconds).to eq(Rafelo::Core::Downloads.max_stream_seconds(Rails.application.config.x.downloads.max_bytes, idle))
  end
end
