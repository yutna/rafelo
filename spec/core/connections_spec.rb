require "rails_helper"
require "erb"
require "prism"
require "puma"
require "puma/configuration"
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

  PumaFetch = Struct.new(:default)
  UNWRITTEN_VALUE = :unwritten
  UNKNOWN_VALUE = :unknown
  PUMA_M2 = "config/puma.rb must call threads exactly once, as a top-level statement " \
            "with one or two plain arguments (BE-21)"
  PUMA_M3 = "config/puma.rb does not read RAILS_MAX_THREADS for the threads maximum " \
            '(expected threads_count = ENV.fetch("RAILS_MAX_THREADS", N) and ' \
            "threads threads_count, threads_count) (BE-21)"
  PUMA_M4 = "config/puma.rb sets max_io_threads; BE-21 sizes the pool for the threads maximum only, " \
            "so max_io_threads must be 0"
  PUMA_M5 = "RAILS_MAX_THREADS must be a whole number of at least 1 (BE-21)"

  # config/puma.rb is Ruby DSL, not ERB. Parse it with Prism and evaluate the
  # top-level write chain before Puma's one `threads` call, as BE-21's "Puma
  # thread count cases" table describes (#2168). The loader returns the
  # effective maximum Puma runs under the current RAILS_MAX_THREADS value, or
  # raises the table's message.
  def puma_threads(source = File.read(Rails.root.join("config/puma.rb")))
    parsed = Prism.parse(source)
    unless parsed.success?
      raise "config/puma.rb does not parse (BE-21): #{parsed.errors.first.message}"
    end

    program = parsed.value
    statements = program.statements.body
    threads_calls = []
    max_io_calls = []
    walk = lambda do |node|
      if dsl_call?(node)
        threads_calls << node if node.name == :threads
        max_io_calls << node if node.name == :max_io_threads
      end
      node.compact_child_nodes.each { |child| walk.call(child) }
    end
    walk.call(program)

    raise PUMA_M2 unless threads_calls.length == 1

    threads_call = threads_calls.first
    call_index = statements.index { |statement| statement.equal?(threads_call) }
    raise PUMA_M2 unless call_index

    arguments = threads_call.arguments&.arguments || []
    raise PUMA_M2 unless (1..2).cover?(arguments.length)
    raise PUMA_M2 unless threads_call.block.nil?
    raise PUMA_M2 unless arguments.all? { |argument| plain_puma_expression?(argument) }

    max_io_calls.each do |call|
      call_arguments = call.arguments&.arguments || []
      valid = call.block.nil? && call_arguments.length == 1 &&
              call_arguments.first.is_a?(Prism::IntegerNode) && call_arguments.first.value.zero?
      raise PUMA_M4 unless valid
    end

    state = {}
    statements[0...call_index].each { |statement| apply_puma_statement(statement, state) }

    maximum = arguments.length == 2 ? arguments[1] : arguments[0]
    value = evaluate_puma_value(maximum, state)
    raise PUMA_M3 unless value.is_a?(PumaFetch)

    effective_puma_threads(value)
  end

  def dsl_call?(node)
    node.is_a?(Prism::CallNode) && (node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode))
  end

  def plain_puma_expression?(node)
    !node.is_a?(Prism::SplatNode) && !node.is_a?(Prism::KeywordHashNode) &&
      !node.is_a?(Prism::BlockArgumentNode) && !node.is_a?(Prism::ForwardingArgumentsNode)
  end

  def apply_puma_statement(statement, state)
    case statement
    when Prism::LocalVariableWriteNode
      mark_puma_writes!(statement.value, state)
      state[statement.name] = evaluate_puma_value(statement.value, state)
    when Prism::LocalVariableOrWriteNode
      current = state.fetch(statement.name, UNWRITTEN_VALUE)
      return if current == UNKNOWN_VALUE || !puma_falsy?(current)

      mark_puma_writes!(statement.value, state)
      state[statement.name] = evaluate_puma_value(statement.value, state)
    when Prism::LocalVariableAndWriteNode
      current = state.fetch(statement.name, UNWRITTEN_VALUE)
      if current == UNWRITTEN_VALUE
        state[statement.name] = nil
      elsif current.is_a?(PumaFetch) || current.is_a?(Integer)
        mark_puma_writes!(statement.value, state)
        state[statement.name] = evaluate_puma_value(statement.value, state)
      else
        state[statement.name] = current
      end
    when Prism::LocalVariableOperatorWriteNode
      state[statement.name] = UNKNOWN_VALUE
      mark_puma_writes!(statement.value, state)
    else
      mark_puma_writes!(statement, state)
    end
  end

  def puma_falsy?(value)
    value == UNWRITTEN_VALUE || value.nil? || value == false
  end

  def mark_puma_writes!(node, state)
    case node
    when Prism::LocalVariableWriteNode, Prism::LocalVariableOrWriteNode,
         Prism::LocalVariableAndWriteNode, Prism::LocalVariableOperatorWriteNode
      state[node.name] = UNKNOWN_VALUE
    when Prism::LocalVariableTargetNode
      state[node.name] = UNKNOWN_VALUE
    end
    node.compact_child_nodes.each { |child| mark_puma_writes!(child, state) }
  end

  def evaluate_puma_value(node, state)
    case node
    when Prism::IntegerNode
      node.value
    when Prism::NilNode
      nil
    when Prism::FalseNode
      false
    when Prism::ParenthesesNode
      body = node.body
      statements = body.is_a?(Prism::StatementsNode) ? body.body : Array(body)
      return UNKNOWN_VALUE unless statements.length == 1

      evaluate_puma_value(statements.first, state)
    when Prism::LocalVariableReadNode
      state.fetch(node.name, UNWRITTEN_VALUE)
    when Prism::LocalVariableWriteNode
      state[node.name] = UNKNOWN_VALUE
      evaluate_puma_value(node.value, state)
    when Prism::CallNode
      evaluate_puma_call(node, state)
    else
      UNKNOWN_VALUE
    end
  end

  def evaluate_puma_call(node, state)
    arguments = node.arguments&.arguments || []
    if node.name == :to_i && !node.receiver.nil? && arguments.empty? && node.block.nil?
      evaluate_puma_value(node.receiver, state)
    elsif node.name == :Integer && node.receiver.nil? && arguments.length == 1 &&
          node.block.nil? && plain_puma_expression?(arguments.first)
      evaluate_puma_value(arguments.first, state)
    elsif node.name == :fetch && node.receiver.is_a?(Prism::ConstantReadNode) &&
          node.receiver.name == :ENV
      fetch_puma_default(node)
    else
      UNKNOWN_VALUE
    end
  end

  def fetch_puma_default(node)
    arguments = node.arguments&.arguments || []
    key = arguments.first
    return UNKNOWN_VALUE unless key.is_a?(Prism::StringNode) && key.unescaped == "RAILS_MAX_THREADS"

    block = node.block
    if block.nil?
      return UNKNOWN_VALUE unless arguments.length == 2

      candidate = arguments[1]
    else
      return UNKNOWN_VALUE unless block.is_a?(Prism::BlockNode) && arguments.length == 1
      return UNKNOWN_VALUE unless block.parameters.nil?

      body = block.body
      return UNKNOWN_VALUE unless body.is_a?(Prism::StatementsNode) && body.body.length == 1

      candidate = body.body.first
    end

    return UNKNOWN_VALUE unless candidate.is_a?(Prism::IntegerNode)
    raise PUMA_M5 if candidate.value < 1

    PumaFetch.new(candidate.value)
  end

  def effective_puma_threads(fetch)
    raw = ENV["RAILS_MAX_THREADS"]
    return fetch.default if raw.nil?

    raise PUMA_M5 unless raw.match?(/\A[1-9][0-9]*\z/)

    raw.to_i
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

  def puma_thread_file(value)
    "threads_count = #{value}\nthreads threads_count, threads_count\n"
  end

  def puma_max_threads_from_configuration(source)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "puma.rb")
      File.write(path, source)
      config = Puma::Configuration.new({ config_files: [ path ], environment: "test" }, {}, ENV)
      config.clamp
      config.options[:max_threads]
    end
  end

  def expect_puma_threads(source, unset:, set:, extra_env: {})
    { nil => unset, "7" => set }.each do |env_value, expected|
      with_env({ "RAILS_MAX_THREADS" => env_value }.merge(extra_env)) do
        expect(puma_threads(source)).to eq(expected), "unset=#{env_value.inspect} source=#{source.inspect}"
        expect(puma_max_threads_from_configuration(source)).to eq(expected)
      end
    end
  end

  def expect_puma_error(source, message, env_values: [ nil, "7" ], extra_env: {})
    env_values.each do |env_value|
      with_env({ "RAILS_MAX_THREADS" => env_value }.merge(extra_env)) do
        expect { puma_threads(source) }.to raise_error(message)
      end
    end
  end

  it "PP1 fails with M1 when the file does not parse" do
    source = "if ENV[\"X\"]\n  threads 3, 3\n"
    parsed = Prism.parse(source)
    expect(parsed.success?).to be(false)
    message = "config/puma.rb does not parse (BE-21): #{parsed.errors.first.message}"
    expect_puma_error(source, message)
  end

  it "PP2 ignores a comment, string, heredoc, or __END__ text holding threads or the fetch" do
    [
      %(# threads ENV.fetch("RAILS_MAX_THREADS", 3)),
      %(text = "threads ENV.fetch('RAILS_MAX_THREADS', 3)"),
      %(text = <<~TEXT\n  threads ENV.fetch("RAILS_MAX_THREADS", 3)\nTEXT),
      %(data = 1\n__END__\nthreads 9, 9\nthreads ENV.fetch("RAILS_MAX_THREADS", 3))
    ].each { |source| expect_puma_error(source, PUMA_M2) }
  end

  it "PC1 reads only a DSL call with a nil or self receiver" do
    fetch = 'ENV.fetch("RAILS_MAX_THREADS", 3)'
    expect_puma_error("some_config.threads #{fetch}\n", PUMA_M2)
    expect_puma_threads(puma_thread_file(fetch).sub("threads threads_count", "self.threads threads_count"),
      unset: 3, set: 7)
  end

  it "PC2 requires exactly one DSL threads call" do
    fetch = 'ENV.fetch("RAILS_MAX_THREADS", 3)'
    expect_puma_error("threads_count = #{fetch}\n", PUMA_M2)
    expect_puma_error(puma_thread_file(fetch) + "threads 9, 9\n", PUMA_M2)
    expect_puma_error(puma_thread_file(fetch) + "if ENV[\"X\"]\n  threads 9, 9\nend\n", PUMA_M2)
  end

  it "PC3 requires the DSL threads call to be a top-level statement" do
    fetch = 'ENV.fetch("RAILS_MAX_THREADS", 3)'
    expect_puma_error("if ENV[\"X\"]\n  threads_count = #{fetch}\n  threads threads_count, threads_count\nend\n",
      PUMA_M2)
    expect_puma_error("threads_count = #{fetch}\nthreads threads_count, threads_count if ENV[\"X\"]\n", PUMA_M2)
  end

  it "PC4 reads the maximum argument of a call with one or two plain arguments" do
    fetch = 'ENV.fetch("RAILS_MAX_THREADS", 3)'
    expect_puma_threads("threads #{fetch}\n", unset: 3, set: 7)
    expect_puma_threads("threads #{fetch}, #{fetch}\n", unset: 3, set: 7)
    expect_puma_error("threads #{fetch}, 16\n", PUMA_M3)
    expect_puma_error("threads *counts\n", PUMA_M2)
    expect_puma_error("threads_count = #{fetch}\nthreads threads_count, threads_count, 3\n", PUMA_M2)
    expect_puma_error("threads_count = #{fetch}\nthreads threads_count, max: 3\n", PUMA_M2)
    expect_puma_error("threads_count = #{fetch}\nthreads threads_count, &block\n", PUMA_M2)
    expect_puma_error("threads(#{fetch}, #{fetch}) { 3 }\n", PUMA_M2)
  end

  it "PC5 does not read the minimum argument" do
    expect_puma_threads("threads 3, ENV.fetch(\"RAILS_MAX_THREADS\", 16)\n", unset: 16, set: 7)
    rails7 = <<~RUBY
      max_threads_count = ENV.fetch("RAILS_MAX_THREADS", 5)
      min_threads_count = ENV.fetch("RAILS_MIN_THREADS") { max_threads_count }
      threads min_threads_count, max_threads_count
    RUBY
    expect_puma_threads(rails7, unset: 5, set: 7, extra_env: { "RAILS_MIN_THREADS" => nil })
  end

  it "PV1 reads the fetch in argument and block forms with one integer default" do
    expect_puma_threads(puma_thread_file('ENV.fetch("RAILS_MAX_THREADS", 3)'), unset: 3, set: 7)
    expect_puma_threads(puma_thread_file("ENV.fetch('RAILS_MAX_THREADS', 4)"), unset: 4, set: 7)
    expect_puma_threads(puma_thread_file('ENV.fetch("RAILS_MAX_THREADS") { 5 }'), unset: 5, set: 7)
    expect_puma_threads(puma_thread_file("ENV.fetch(\"RAILS_MAX_THREADS\") do\n  6\nend"), unset: 6, set: 7)
    crlf = "threads_count = ENV.fetch(\"RAILS_MAX_THREADS\", 3)  \r\nthreads threads_count, threads_count\r\n"
    expect_puma_threads(crlf, unset: 3, set: 7)
    [
      'ENV.fetch("RAILS_MAX_THREADS")',
      'ENV.fetch("RAILS_MAX_THREADS", 3) { 9 }',
      'ENV.fetch("OTHER", 3)',
      'ENV.fetch("RAILS_MAX_THREADS", "3")',
      'ENV.fetch("RAILS_MAX_THREADS", nil)'
    ].each { |fetch| expect_puma_error(puma_thread_file(fetch), PUMA_M3) }
  end

  it "PV2 restates the value through parentheses, Integer(x), and x.to_i" do
    [
      '(ENV.fetch("RAILS_MAX_THREADS", 3))',
      'ENV.fetch("RAILS_MAX_THREADS", 3).to_i',
      'Integer(ENV.fetch("RAILS_MAX_THREADS", 3))',
      'Integer((ENV.fetch("RAILS_MAX_THREADS", 3)).to_i)'
    ].each { |value| expect_puma_threads(puma_thread_file(value), unset: 3, set: 7) }
    [
      'ENV.fetch("RAILS_MAX_THREADS", 3).to_i(16)',
      'Integer(ENV.fetch("RAILS_MAX_THREADS", 3), 16)',
      '(ENV.fetch("RAILS_MAX_THREADS", 3); 3)'
    ].each { |value| expect_puma_error(puma_thread_file(value), PUMA_M3) }
  end

  it "PV3 reads a local variable by any name from the writes before the statement" do
    expect_puma_threads(<<~RUBY, unset: 3, set: 7)
      max = ENV.fetch("RAILS_MAX_THREADS", 3)
      threads_count = max
      threads threads_count, threads_count
    RUBY
    expect_puma_threads(<<~RUBY, unset: 5, set: 7)
      max_threads_count = ENV.fetch("RAILS_MAX_THREADS", 5)
      threads max_threads_count, max_threads_count
    RUBY
    expect_puma_error("threads threads_count, threads_count\n", PUMA_M3)
  end

  it "PV4 rejects an integer literal, nil, or false as the maximum source" do
    expect_puma_error(puma_thread_file("5"), PUMA_M3)
    expect_puma_error("threads 5, 5\n", PUMA_M3)
    expect_puma_error("threads_count = nil\nthreads threads_count, threads_count\n", PUMA_M3)
    expect_puma_error("threads_count = false\nthreads threads_count, threads_count\n", PUMA_M3)
  end

  it "PV5 treats any other value expression as unknown" do
    [
      'ENV.fetch("RAILS_MAX_THREADS", 3) + 1',
      'ENV.fetch("RAILS_OTHER", 3)',
      'ENV.fetch("RAILS_MAX_THREADS", 3) || 4',
      'ENV["RAILS_MAX_THREADS"]',
      'true ? 3 : 4',
      "DEFAULT_THREADS",
      '"3"',
      "compute_threads"
    ].each { |value| expect_puma_error(puma_thread_file(value), PUMA_M3) }
    expect_puma_error("threads ENV.fetch(\"RAILS_MAX_THREADS\", 3) + 1\n", PUMA_M3)
  end

  it "PW1 applies a top-level plain write before the call; the last write wins" do
    expect_puma_threads(<<~RUBY, unset: 3, set: 7)
      threads_count = 9
      threads_count = ENV.fetch("RAILS_MAX_THREADS", 3)
      threads threads_count, threads_count
    RUBY
  end

  it "PW2 applies ||= only when the variable is unwritten, nil, or false" do
    fetch = 'ENV.fetch("RAILS_MAX_THREADS", 3)'
    expect_puma_error("threads_count = 5\nthreads_count ||= #{fetch}\nthreads threads_count, threads_count\n", PUMA_M3)
    expect_puma_error("threads_count = compute_threads\nthreads_count ||= #{fetch}\n" \
      "threads threads_count, threads_count\n", PUMA_M3)
    expect_puma_threads("threads_count = #{fetch}\nthreads_count ||= 5\nthreads threads_count, threads_count\n",
      unset: 3, set: 7)
    expect_puma_threads("threads_count ||= #{fetch}\nthreads threads_count, threads_count\n", unset: 3, set: 7)
    expect_puma_threads("threads_count = nil\nthreads_count ||= #{fetch}\nthreads threads_count, threads_count\n",
      unset: 3, set: 7)
    expect_puma_threads("threads_count = false\nthreads_count ||= #{fetch}\nthreads threads_count, threads_count\n",
      unset: 3, set: 7)
  end

  it "PW3 applies &&= only when the variable holds the fetch or an integer" do
    fetch = 'ENV.fetch("RAILS_MAX_THREADS", 3)'
    expect_puma_error("threads_count &&= #{fetch}\nthreads threads_count, threads_count\n", PUMA_M3)
    expect_puma_error("threads_count = #{fetch}\nthreads_count &&= 5\nthreads threads_count, threads_count\n", PUMA_M3)
    expect_puma_error("threads_count = nil\nthreads_count &&= #{fetch}\nthreads threads_count, threads_count\n",
      PUMA_M3)
    expect_puma_error("threads_count = false\nthreads_count &&= #{fetch}\nthreads threads_count, threads_count\n",
      PUMA_M3)
    expect_puma_threads("threads_count = 5\nthreads_count &&= #{fetch}\nthreads threads_count, threads_count\n",
      unset: 3, set: 7)
  end

  it "PW4 makes a variable unknown after an operator, multiple, nested, or expression write" do
    fetch = 'ENV.fetch("RAILS_MAX_THREADS", 3)'
    expect_puma_error("threads_count = #{fetch}\nthreads_count += 1\nthreads threads_count, threads_count\n", PUMA_M3)
    expect_puma_error("threads_count, other = #{fetch}, 1\nthreads threads_count, threads_count\n", PUMA_M3)
    expect_puma_error("threads_count = #{fetch}\nif ENV[\"X\"]\n  threads_count = 9\nend\n" \
      "threads threads_count, threads_count\n", PUMA_M3)
    expect_puma_error("threads_count = #{fetch}\nfoo(threads_count = 9)\nthreads threads_count, threads_count\n",
      PUMA_M3)
    expect_puma_threads(<<~RUBY, unset: 3, set: 7)
      if ENV["X"]
        threads_count = 9
      end
      threads_count = ENV.fetch("RAILS_MAX_THREADS", 3)
      threads threads_count, threads_count
    RUBY
  end

  it "PW5 ignores a write after the threads call" do
    expect_puma_threads(<<~RUBY, unset: 3, set: 7)
      threads_count = ENV.fetch("RAILS_MAX_THREADS", 3)
      threads threads_count, threads_count
      threads_count = 9
    RUBY
  end

  it "PI1 allows only max_io_threads 0" do
    fetch = 'ENV.fetch("RAILS_MAX_THREADS", 3)'
    expect_puma_error(puma_thread_file(fetch) + "max_io_threads 5\n", PUMA_M4)
    expect_puma_error("max_io_threads 5\n" + puma_thread_file(fetch), PUMA_M4)
    expect_puma_error("max_io_threads\n" + puma_thread_file(fetch), PUMA_M4)
    expect_puma_threads(puma_thread_file(fetch) + "max_io_threads 0\n", unset: 3, set: 7)
    expect_puma_threads("max_io_threads(0)\n" + puma_thread_file(fetch), unset: 3, set: 7)
  end

  it "PE1 rejects a non-whole count or a fetch default below 1" do
    fetch = puma_thread_file('ENV.fetch("RAILS_MAX_THREADS", 3)')
    expect_puma_threads(fetch, unset: 3, set: 7)
    expect_puma_error(fetch, PUMA_M5, env_values: [ "0", "010", "5abc" ])
    [ "0", "-1" ].each do |default|
      source = puma_thread_file("ENV.fetch(\"RAILS_MAX_THREADS\", #{default})")
      expect_puma_error(source, PUMA_M5)
    end
  end

  it "PN1 gives every row above one named example that checks its result and Puma's answer" do
    source = File.read(__FILE__)
    %w[PP1 PP2 PC1 PC2 PC3 PC4 PC5 PV1 PV2 PV3 PV4 PV5 PW1 PW2 PW3 PW4 PW5 PI1 PE1].each do |row|
      expect(source).to include(%(it "#{row} )), "missing example for #{row}"
    end
  end

  it "PN2 accepts the repository's config/puma.rb for both profiles and matches core.yml" do
    PROFILES.each_key do |profile|
      env = deploy_for(profile).fetch("env").fetch("clear")
      with_env(env) do
        expected = Integer(env.fetch("RAILS_MAX_THREADS"))
        expect(puma_threads).to eq(expected)
        config_source = File.read(Rails.root.join("config/puma.rb"))
        expect(puma_max_threads_from_configuration(config_source)).to eq(expected)
      end
    end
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
