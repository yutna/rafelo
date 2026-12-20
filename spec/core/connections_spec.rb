require "rails_helper"
require "erb"
require "prism"
require "tmpdir"
require "yaml"

RSpec.describe "Connection arithmetic" do
  PROFILES = {
    "single-host" => "config/deploy.yml",
    "multi-host" => "config/deploy.multi.yml"
  }.freeze

  def load_yaml(path)
    YAML.safe_load(ERB.new(File.read(Rails.root.join(path))).result, aliases: true)
  end

  def deploy_for(profile)
    load_yaml(PROFILES.fetch(profile))
  end

  # config/puma.rb is Ruby DSL, not ERB; parse it with Ruby's own parser and
  # read the count's source, then apply the same environment the config files
  # read (BE-21, #1657, #2150, #2162). The two `ENV.fetch` forms are accepted
  # with the ordinary Ruby spellings of a count: parentheses, `Integer(...)`
  # or `.to_i`, an `||=`/`&&=` write, or the direct `threads` DSL call. A
  # comment, a literal, an arithmetic expression or another env var cannot
  # stand in for the fetch.
  def puma_threads(source = File.read(Rails.root.join("config/puma.rb")))
    default = puma_thread_default(source)
    unless default
      raise "config/puma.rb does not read RAILS_MAX_THREADS " \
            '(expected threads_count = ENV.fetch("RAILS_MAX_THREADS", N))'
    end

    ENV.fetch("RAILS_MAX_THREADS", default).to_i
  end

  def puma_thread_default(source)
    assignments = []
    threads_calls = []
    walk = lambda do |node|
      if node.is_a?(Prism::LocalVariableWriteNode) ||
         node.is_a?(Prism::LocalVariableOrWriteNode) ||
         node.is_a?(Prism::LocalVariableAndWriteNode)
        assignments << node.value if node.name == :threads_count
      elsif node.is_a?(Prism::CallNode) && node.name == :threads
        threads_calls << node
      end
      node.compact_child_nodes.each { |child| walk.call(child) }
    end
    walk.call(Prism.parse(source).value)

    value = assignments.last || threads_calls.last&.arguments&.arguments&.first
    fetch_default(value)
  end

  # Unwrap the spellings that only restate the same value, then require the
  # `ENV.fetch("RAILS_MAX_THREADS", n)` argument or block form.
  def fetch_default(value)
    value = unwrap_thread_source(value)
    return unless value.is_a?(Prism::CallNode) && value.name == :fetch

    receiver = value.receiver
    return unless receiver.is_a?(Prism::ConstantReadNode) && receiver.name == :ENV

    arguments = value.arguments&.arguments || []
    return unless arguments[0].is_a?(Prism::StringNode) && arguments[0].unescaped == "RAILS_MAX_THREADS"

    candidate = arguments[1] || value.block&.body&.body&.last
    candidate.value if candidate.is_a?(Prism::IntegerNode)
  end

  def unwrap_thread_source(value)
    loop do
      case value
      when Prism::ParenthesesNode
        body = value.body
        value = body.is_a?(Prism::StatementsNode) ? body.body.last : body
      when Prism::CallNode
        case value.name
        when :to_i then value = value.receiver
        when :Integer then value = value.arguments&.arguments&.first
        else return value
        end
      else
        return value
      end
    end
  end

  def assert_puma_threads!(core, puma_threads:)
    actual = core.fetch("puma_threads").to_i
    return if actual == puma_threads

    raise "BE-21: config/core.yml puma_threads is #{actual}, but Puma uses #{puma_threads}"
  end

  def runtime
    {
      executor_size: Rails.application.config.x.executor.size,
      upstream_deadline_seconds: Rails.application.config.x.requests.upstream_deadline_seconds,
      job_deadline_seconds: Rails.application.config.x.jobs.upstream_deadline_seconds,
      refresh_timeout_seconds: Rails.application.config.x.sessions.refresh_timeout_seconds,
      download_cap: Rails.application.config.x.downloads.max_concurrent,
      download_max_bytes: Rails.application.config.x.downloads.max_bytes,
      download_idle_timeout_seconds: Rails.application.config.x.downloads.idle_timeout_seconds
    }
  end

  def with_env(values)
    saved = values.keys.to_h { |key| [ key, ENV[key] ] }
    values.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value.to_s }
    yield
  ensure
    saved.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  def database_pools
    production = load_yaml("config/database.yml").fetch("production")
    %w[primary migration].to_h do |role|
      config = production.fetch(role)
      unless config.key?("max_connections") || config.key?("pool")
        raise "config/database.yml production.#{role} has no max_connections"
      end

      [ role, ActiveRecord::DatabaseConfigurations::HashConfig.new("production", role, config).max_connections ]
    end
  end

  def host_count(role)
    role = role.fetch("hosts") if role.is_a?(Hash)
    Array(role).length
  end

  def queue_hosts(profile)
    deploy = deploy_for(profile)
    env = deploy.fetch("env").fetch("clear")
    hosts = 0
    hosts += host_count(deploy.dig("servers", "web")) if env.key?("SOLID_QUEUE_IN_PUMA")
    hosts += host_count(deploy.dig("servers", "job"))
    hosts
  end

  def queue_config
    load_yaml("config/queue.yml").fetch("production")
  end

  def arithmetic(profile, deploy: nil, budgets: nil, runtime: nil)
    deploy ||= deploy_for(profile)
    profile_env = deploy.fetch("env").fetch("clear")

    with_env(profile_env) do
      ConnectionArithmetic.new(
        name: profile,
        deploy: deploy,
        database: database_pools,
        queue: load_yaml("config/queue.yml").fetch("production"),
        budgets: budgets || load_yaml("config/budgets.yml"),
        runtime: runtime || self.runtime,
        upstreams: load_yaml("config/upstreams.yml").fetch("production"),
        recurring: load_yaml("config/recurring.yml").fetch("production", {})
      )
    end
  end

  it "reads Puma threads from the same environment variable config/puma.rb uses" do
    PROFILES.each_key do |profile|
      env = deploy_for(profile).fetch("env").fetch("clear")

      with_env(env) do
        expect(puma_threads).to eq(Integer(env.fetch("RAILS_MAX_THREADS")))
      end
    end
  end

  it "reads the Puma thread count from the standard forms, spacing, and line endings" do
    with_env("RAILS_MAX_THREADS" => nil) do
      expect(puma_threads('threads_count = ENV.fetch("RAILS_MAX_THREADS", 3)')).to eq(3)
      expect(puma_threads("threads_count = ENV.fetch(\"RAILS_MAX_THREADS\", 3)  \r\n")).to eq(3)
      expect(puma_threads(%(threads_count = ENV.fetch('RAILS_MAX_THREADS', 7)))).to eq(7)
      expect(puma_threads('threads_count = ENV.fetch("RAILS_MAX_THREADS") { 5 }')).to eq(5)
    end
  end

  it "reads the Puma thread count through the ordinary Ruby spellings of the same fetch" do
    with_env("RAILS_MAX_THREADS" => nil) do
      expect(puma_threads('threads_count = (ENV.fetch("RAILS_MAX_THREADS", 3))')).to eq(3)
      expect(puma_threads('threads_count = ENV.fetch("RAILS_MAX_THREADS", 3).to_i')).to eq(3)
      expect(puma_threads('threads_count = Integer(ENV.fetch("RAILS_MAX_THREADS", 3))')).to eq(3)
      expect(puma_threads('threads_count ||= ENV.fetch("RAILS_MAX_THREADS", 3)')).to eq(3)
      expect(puma_threads('threads_count &&= ENV.fetch("RAILS_MAX_THREADS", 3)')).to eq(3)
      expect(puma_threads('threads ENV.fetch("RAILS_MAX_THREADS", 3), ENV.fetch("RAILS_MAX_THREADS", 3)'))
        .to eq(3)
      expect(puma_threads("if ENV['X']\nthreads_count = ENV.fetch(\"RAILS_MAX_THREADS\", 3)\nend\n"))
        .to eq(3)
    end
  end

  it "fails the puma-thread loader canary when config/puma.rb reads no thread count" do
    expect { puma_threads("threads_count = 5\n") }
      .to raise_error(/config\/puma\.rb does not read RAILS_MAX_THREADS/)
  end

  it "fails the puma-thread loader canary when the fetch is only part of an expression" do
    expect { puma_threads('threads_count = ENV.fetch("RAILS_MAX_THREADS", 3) + 1') }
      .to raise_error(/config\/puma\.rb does not read RAILS_MAX_THREADS/)
  end

  it "fails the puma-thread loader canary when only a comment holds the ENV.fetch" do
    source = %(# threads_count = ENV.fetch("RAILS_MAX_THREADS", 3)\nthreads_count = 9\n)

    expect { puma_threads(source) }
      .to raise_error(/config\/puma\.rb does not read RAILS_MAX_THREADS/)
  end

  it "keeps core.yml puma_threads equal to Puma's thread count" do
    core = load_yaml("config/core.yml").fetch(Rails.env)

    expect { assert_puma_threads!(core, puma_threads: puma_threads) }.not_to raise_error
  end

  it "fails the puma-thread canary when a core.yml file holds a different literal" do
    Dir.mktmpdir do |dir|
      path = File.join(dir, "core.yml")
      config = load_yaml("config/core.yml")
      config.fetch(Rails.env)["puma_threads"] = puma_threads + 1
      File.write(path, config.to_yaml)

      core = load_yaml(path).fetch(Rails.env)
      expect { assert_puma_threads!(core, puma_threads: puma_threads) }
        .to raise_error(/BE-21: config\/core\.yml puma_threads is .*but Puma uses/)
    end
  end

  it "derives the pool from the typed executor and download sizes" do
    core = load_yaml("config/core.yml").fetch(Rails.env)
    expected = ENV.fetch("RAILS_MAX_THREADS", 3).to_i +
      core.fetch("executor").fetch("size").to_i +
      Rafelo::Core::Downloads.max_concurrent(core) + 1

    expect(database_pools.fetch("primary")).to eq(expected)
    expect(database_pools.fetch("migration")).to eq(expected)
  end

  it "sums every process kind from its configured capacity" do
    PROFILES.each_key do |profile|
      report = arithmetic(profile).check!

      expect(report.process_kinds.map(&:name)).to contain_exactly(
        "puma", "solid_queue_supervisor", "solid_queue_worker", "solid_queue_dispatcher", "solid_queue_scheduler"
      )
      expect(report.total).to eq(report.process_kinds.sum { |kind| kind.count * kind.capacity })
      expect(report.database.keys).to contain_exactly("primary", "migration")
    end
  end

  it "sizes each process kind from the deploy and runtime values" do
    PROFILES.each_key do |profile|
      report = arithmetic(profile).check!
      env = deploy_for(profile).fetch("env").fetch("clear")
      kinds = report.process_kinds.to_h { |kind| [ kind.name, kind ] }

      expect(kinds.fetch("puma").count)
        .to eq(host_count(deploy_for(profile).dig("servers", "web")) * Integer(env.fetch("WEB_CONCURRENCY")))
      expect(kinds.fetch("puma").capacity).to eq(
        Integer(env.fetch("RAILS_MAX_THREADS")) + report.executor_size + report.download_cap +
          ConnectionArithmetic::POLLING_CONNECTIONS
      )

      workers = queue_config.fetch("workers")
      expect(report.process_kinds.select { |kind| kind.name == "solid_queue_worker" }.map(&:capacity))
        .to eq(workers.map { |worker| Integer(worker.fetch("threads", 3)) + ConnectionArithmetic::QUEUE_OVERHEAD })
      expect(kinds.fetch("solid_queue_worker").count).to eq(
        workers.sum { |worker| Integer(worker.fetch("processes", 1)) } * queue_hosts(profile)
      )
      expect(kinds.fetch("solid_queue_supervisor").count).to eq(queue_hosts(profile))
      expect(kinds.fetch("solid_queue_supervisor").capacity).to eq(ConnectionArithmetic::SUPERVISOR_CONNECTIONS)
      expect(kinds.fetch("solid_queue_dispatcher").count).to eq(queue_hosts(profile))
      expect(kinds.fetch("solid_queue_dispatcher").capacity).to eq(ConnectionArithmetic::DISPATCHER_CONNECTIONS)
      expect(kinds.fetch("solid_queue_scheduler").count).to eq(queue_hosts(profile))
      expect(kinds.fetch("solid_queue_scheduler").capacity).to eq(ConnectionArithmetic::SCHEDULER_CONNECTIONS)
    end
  end

  it "keeps the proxy, request, upstream, and refresh timeouts in order for both profiles" do
    PROFILES.each_key do |profile|
      report = arithmetic(profile).check!

      cap = report.stored_stream_cap_seconds
      expect(cap).to be_positive
      expect(report.thruster_write_timeout).to be >= cap
      expect(report.proxy_response_timeout).to be >= cap
      expect(report.proxy_response_timeout).to be > report.request_deadline
      expect(report.request_deadline).to be > report.upstreams.fetch("api").fetch("read_timeout")
      margin = Rafelo::Core::SessionRefresher::CLAIM_MARGIN_SECONDS
      expect(report.refresh_timeout).to be > margin
      refresh_deadline = [ report.request_deadline, report.job_deadline, report.refresh_timeout - margin ].min
      expect(refresh_deadline).to be_positive
      expect(refresh_deadline).to be < report.refresh_timeout
    end
  end

  it "fails the edge timeout canary when Thruster's write timeout is below the stored-stream cap" do
    PROFILES.each_key do |profile|
      [ 30, nil ].each do |value|
        deploy = deploy_for(profile)
        if value.nil?
          deploy.fetch("env").fetch("clear").delete("HTTP_WRITE_TIMEOUT")
        else
          deploy.fetch("env").fetch("clear")["HTTP_WRITE_TIMEOUT"] = value
        end

        expect { arithmetic(profile, deploy: deploy).check! }
          .to raise_error(/BE-21: #{profile}: Thruster write timeout .*stored-stream absolute cap/)
      end
    end
  end

  it "fails the edge timeout canary when kamal-proxy's response timeout is below the stored-stream cap" do
    PROFILES.each_key do |profile|
      [ 30, nil ].each do |value|
        deploy = deploy_for(profile)
        if value.nil?
          deploy.fetch("proxy").delete("response_timeout")
        else
          deploy.fetch("proxy")["response_timeout"] = value
        end

        expect { arithmetic(profile, deploy: deploy).check! }
          .to raise_error(/BE-21: #{profile}: proxy response timeout .*stored-stream absolute cap/)
      end
    end
  end

  it "fails the single-host canary when Puma workers exceed the budget" do
    deploy = deploy_for("single-host")
    deploy.fetch("env").fetch("clear")["WEB_CONCURRENCY"] = 20

    expect { arithmetic("single-host", deploy: deploy).check! }
      .to raise_error(/BE-21: single-host: .*exceed the budget/)
  end

  it "fails the multi-host canary when job workers exceed the budget" do
    deploy = deploy_for("multi-host")
    deploy.fetch("env").fetch("clear")["JOB_CONCURRENCY"] = 20

    expect { arithmetic("multi-host", deploy: deploy).check! }
      .to raise_error(/BE-21: multi-host: .*exceed the budget/)
  end

  it "fails the pool canary in each profile when the executor grows past the pool" do
    PROFILES.each_key do |profile|
      deploy = deploy_for(profile)
      pool = with_env(deploy.fetch("env").fetch("clear")) { database_pools.fetch("primary") }

      expect { arithmetic(profile, runtime: runtime.merge(executor_size: 20)).check! }
        .to raise_error(/BE-21: #{profile}: puma can hold .* but the primary pool is #{pool}/)
    end
  end

  it "fails the refresh-claim canary when the refresh timeout does not exceed the claim margin" do
    PROFILES.each_key do |profile|
      margin = Rafelo::Core::SessionRefresher::CLAIM_MARGIN_SECONDS

      expect { arithmetic(profile, runtime: runtime.merge(refresh_timeout_seconds: margin)).check! }
        .to raise_error(/BE-21: #{profile}: refresh call deadline .*must stay below sessions\.refresh_timeout_seconds/)
    end
  end

  it "fails the refresh-claim canary when the bounded call cannot outlast the token read timeout" do
    PROFILES.each_key do |profile|
      margin = Rafelo::Core::SessionRefresher::CLAIM_MARGIN_SECONDS
      read_timeout = Integer(load_yaml("config/upstreams.yml").fetch("production").fetch("api").fetch("read_timeout"))

      expect { arithmetic(profile, runtime: runtime.merge(refresh_timeout_seconds: read_timeout + margin)).check! }
        .to raise_error(/BE-21: #{profile}: sessions\.refresh_timeout_seconds .*must exceed the token upstream read timeout #{read_timeout}/)
    end
  end

  it "fails on a missing arithmetic key instead of defaulting it" do
    deploy = deploy_for("single-host")
    deploy.fetch("env").fetch("clear").delete("WEB_CONCURRENCY")

    expect { arithmetic("single-host", deploy: deploy).check! }.to raise_error(KeyError, /WEB_CONCURRENCY/)
  end
end
