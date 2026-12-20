require "rails_helper"
require "stringio"
require Rails.root.join("engines/core/db/migrate/20261220000000_add_viewer_id_presence_checks").to_s
require Rails.root.join("engines/core/db/migrate/20261220000100_validate_viewer_id_presence_checks").to_s

# Exercises the viewer-id check migrations in a scratch database: legacy blank
# rows keep the constraint NOT VALID with a manual validation notice instead of
# aborting the upgrade, clean tables validate in one pass, and StrongMigrations'
# session timeouts survive a rescued legacy row (BE-22, BE-17).
RSpec.describe "Viewer id presence migration", :database_roles,
               if: DatabaseRoleSpecs.available?("rafelo_viewer_migration") do
  let(:scratch) { ScratchDatabase.new("rafelo_viewer_migration") }
  let(:checks) { ValidateViewerIdPresenceChecks::CHECKS }

  before do
    scratch.create!
    @created = true
    config = ActiveRecord::DatabaseConfigurations::HashConfig.new(
      "test", "viewer_migration", scratch.options.merge(adapter: "postgresql")
    )
    pool_config = ActiveRecord::ConnectionAdapters::PoolConfig.new(
      ActiveRecord::Base, config, :writing, :default
    )
    @pool = ActiveRecord::ConnectionAdapters::ConnectionPool.new(pool_config)
    @connection = @pool.checkout
    @connection.execute(<<~SQL)
      CREATE TABLE core_sessions (id bigserial PRIMARY KEY, viewer_id character varying NOT NULL);
      CREATE TABLE core_exports (id bigserial PRIMARY KEY, viewer_id character varying NOT NULL);
      CREATE TABLE core_idempotency_keys (id bigserial PRIMARY KEY, viewer_id character varying NOT NULL);
    SQL
  end

  after do
    @pool&.disconnect!
    scratch.drop! if @created
    scratch.close
  end

  def add_constraints
    AddViewerIdPresenceChecks.new.exec_migration(@connection, :up)
  end

  def validate_constraints
    migration = ValidateViewerIdPresenceChecks.new
    migration.safety_assured do
      migration.exec_migration(@connection, :up)
    end
  end

  def states
    names = checks.values.map { |name| @connection.quote(name) }.join(", ")
    @connection.select_rows("SELECT conname, convalidated FROM pg_constraint WHERE conname IN (#{names})").to_h
  end

  it "pins the table-to-constraint mapping" do
    expect(checks).to eq(
      core_sessions: "core_sessions_viewer_id_not_blank",
      core_exports: "core_exports_viewer_id_not_blank",
      core_idempotency_keys: "core_idempotency_keys_viewer_id_not_blank"
    )
  end

  it "keeps all constraints NOT VALID with notices for legacy blank rows, and refuses new blank ids" do
    %w[core_sessions core_exports core_idempotency_keys].each do |table|
      @connection.execute("INSERT INTO #{table} (viewer_id) VALUES ('')")
    end
    quietly { add_constraints }

    expect { validate_constraints }
      .to output(
        /core_sessions: keeping core_sessions_viewer_id_not_blank NOT VALID.*ALTER TABLE core_sessions VALIDATE CONSTRAINT core_sessions_viewer_id_not_blank.*core_exports: keeping core_exports_viewer_id_not_blank NOT VALID.*core_idempotency_keys: keeping core_idempotency_keys_viewer_id_not_blank NOT VALID/m
      ).to_stdout
    expect(states).to eq(checks.values.index_with(false))

    expect { @connection.execute("INSERT INTO core_sessions (viewer_id) VALUES ('')") }
      .to raise_error(ActiveRecord::StatementInvalid, /core_sessions_viewer_id_not_blank/)

    %w[core_sessions core_exports core_idempotency_keys].each do |table|
      @connection.execute("DELETE FROM #{table}")
      @connection.execute("ALTER TABLE #{table} VALIDATE CONSTRAINT #{checks.fetch(table.to_sym)}")
    end
    expect(states).to eq(checks.values.index_with(true))
  end

  it "validates clean tables while a legacy-blank table stays NOT VALID and keeps the timeouts" do
    @connection.execute("INSERT INTO core_sessions (viewer_id) VALUES ('')")
    quietly { add_constraints }
    @connection.execute("RESET statement_timeout")
    @connection.execute("RESET lock_timeout")
    expect(@connection.select_value("SHOW statement_timeout")).to eq("0")
    expect(@connection.select_value("SHOW lock_timeout")).to eq("0")

    quietly { validate_constraints }

    expect(states).to eq(
      "core_sessions_viewer_id_not_blank" => false,
      "core_exports_viewer_id_not_blank" => true,
      "core_idempotency_keys_viewer_id_not_blank" => true
    )
    expect(@connection.select_value("SHOW statement_timeout")).to eq("2min")
    expect(@connection.select_value("SHOW lock_timeout")).to eq("10s")
  end

  it "validates every constraint when no legacy blank rows exist" do
    quietly { add_constraints }
    quietly { validate_constraints }

    expect(states).to eq(checks.values.index_with(true))
  end

  def quietly
    original = $stdout
    $stdout = StringIO.new
    yield
  ensure
    $stdout = original
  end
end
