require "rails_helper"
require "yaml"

RSpec.describe Rafelo::Core::AuditPartitions do
  let(:partitions) { described_class.new }

  it "creates the current and next month plus the DEFAULT partition" do
    partitions.ensure!

    expect(Rails.application.config.time_zone).to eq("UTC")
    now = Time.current.beginning_of_month
    expect(partitions.partitions.keys).to include(
      "core_audit_events_#{now.strftime("%Y_%m")}",
      "core_audit_events_#{(now + 1.month).strftime("%Y_%m")}"
    )
    expect(partitions.default_rows).to eq(0)
  end

  it "alerts when the DEFAULT partition holds a row" do
    Rafelo::Core::AuditEvent.create!(
      occurred_at: 2.years.from_now,
      event: "write",
      outcome: "success",
      created_at: Time.current
    )

    expect(Rails.error).to receive(:report).with(
      instance_of(described_class::DefaultPartitionOccupied),
      handled: false,
      context: {
        partition: described_class::DEFAULT_TABLE,
        database_role: ActiveRecord::Base.connection.select_value("SELECT current_user").to_s,
        rows: 1
      }
    )

    expect(partitions.alert_default!).to be(true)
  end

  describe "a restricted runtime role" do
    # The GRANT statements are setup, not a page query; the per-example scan
    # would count the repeated GRANT SELECT as an N+1. The privileges the test
    # checks are still scanned one table at a time below.
    before(:all) do
      @role = "acme_runtime_spec"
      @connection = ActiveRecord::Base.connection
      @connection.execute("DROP ROLE IF EXISTS #{@role}")
      @connection.execute("CREATE ROLE #{@role} NOSUPERUSER")
      @partitions = described_class.new
      @partitions.ensure!(restrict_role: @role)
    end

    after(:all) do
      @connection.execute("DROP OWNED BY #{@role}") rescue nil
      @connection.execute("DROP ROLE IF EXISTS #{@role}") rescue nil
    end

    it "restricts a runtime role on the parent, DEFAULT, and monthly partitions" do
      [ "core_audit_events", "core_audit_events_default", *@partitions.partitions.keys ].each do |table|
        privileges = expect_no_n_plus_one_queries do
          @connection.select_one(<<~SQL)
            SELECT
              has_table_privilege('#{@role}', '#{table}', 'INSERT') AS insert,
              has_table_privilege('#{@role}', '#{table}', 'SELECT') AS select,
              has_table_privilege('#{@role}', '#{table}', 'UPDATE') AS update,
              has_table_privilege('#{@role}', '#{table}', 'DELETE') AS delete,
              has_table_privilege('#{@role}', '#{table}', 'TRUNCATE') AS truncate
          SQL
        end

        expect(privileges).to eq(
          "insert" => true, "select" => true, "update" => false, "delete" => false, "truncate" => false
        ), table
      end
    end
  end

  it "runs the hourly maintenance job" do
    expect { Rafelo::Core::AuditPartitionMaintenanceJob.perform_now }.not_to raise_error
    config = YAML.load_file(Rails.root.join("config/recurring.yml"), aliases: true)
    expect(config.dig("production", "audit_partition_maintenance", "class"))
      .to eq("Rafelo::Core::AuditPartitionMaintenanceJob")
  end

  it "releases the migration role connection after the maintenance job" do
    partitions = instance_double(described_class, ensure!: true, alert_default!: false, drop_old_partitions!: [])
    allow(described_class).to receive(:new).and_return(partitions)
    config = ActiveRecord::DatabaseConfigurations::HashConfig.new(
      "test", "migration", ActiveRecord::Base.connection_db_config.configuration_hash
    )
    pool = ActiveRecord::ConnectionAdapters::ConnectionPool.new(
      ActiveRecord::ConnectionAdapters::PoolConfig.new(ActiveRecord::Base, config, :writing, :default)
    )
    begin
      pool.with_connection { |connection| connection.select_value("select 1") }
      expect(pool.connections).not_to be_empty
      allow(Rafelo::Core::MigrationRecord).to receive(:connection_pool).and_return(pool)
      allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new("production"))

      Rafelo::Core::AuditPartitionMaintenanceJob.perform_now

      expect(pool.connections).to be_empty
    ensure
      pool.disconnect!
    end
  end

  it "releases the migration role connection when the maintenance job raises" do
    partitions = instance_double(described_class, ensure!: true, alert_default!: false, drop_old_partitions!: [])
    allow(partitions).to receive(:ensure!).and_raise("partition maintenance failed")
    allow(described_class).to receive(:new).and_return(partitions)
    pool = instance_double(ActiveRecord::ConnectionAdapters::ConnectionPool, disconnect!: nil)
    allow(Rafelo::Core::MigrationRecord).to receive(:connection_pool).and_return(pool)
    allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new("production"))

    expect { Rafelo::Core::AuditPartitionMaintenanceJob.perform_now }
      .to raise_error("partition maintenance failed")

    expect(pool).to have_received(:disconnect!).once
  end

  it "leaves the shared pool alone outside production" do
    allow(Rafelo::Core::MigrationRecord).to receive(:connection_pool).and_call_original

    expect { Rafelo::Core::AuditPartitionMaintenanceJob.perform_now }.not_to raise_error

    expect(Rafelo::Core::MigrationRecord).not_to have_received(:connection_pool)
  end

  it "drops only whole months older than the retention period" do
    connection = ActiveRecord::Base.connection
    connection.execute(<<~SQL)
      CREATE TABLE IF NOT EXISTS core_audit_events_2024_01
        PARTITION OF core_audit_events
        FOR VALUES FROM ('2024-01-01') TO ('2024-02-01')
    SQL
    Rafelo::Core::AuditEvent.create!(
      occurred_at: Time.zone.parse("2024-01-15"),
      event: "write",
      outcome: "success",
      created_at: Time.current
    )

    partitions.drop_old_partitions!(at: Time.zone.parse("2026-11-13"), retention_days: 365)

    expect(connection.table_exists?("core_audit_events_2024_01")).to be(false)
    expect(connection.table_exists?("core_audit_events_#{Time.current.strftime("%Y_%m")}")).to be(true)
  end
end
