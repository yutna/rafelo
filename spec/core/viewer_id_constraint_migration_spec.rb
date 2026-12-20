require "rails_helper"
require "stringio"
require Rails.root.join("engines/core/db/migrate/20261220000000_add_viewer_id_presence_checks").to_s
require Rails.root.join("engines/core/db/migrate/20261220000100_validate_viewer_id_presence_checks").to_s

# Exercises the viewer-id check migrations in a scratch database: legacy blank
# rows keep the constraint NOT VALID with a manual validation notice instead of
# aborting the upgrade, and clean tables validate in one pass (BE-22, BE-17).
RSpec.describe "Viewer id presence migration", :database_roles,
               if: DatabaseRoleSpecs.available?("rafelo_viewer_migration") do
  let(:scratch) { ScratchDatabase.new("rafelo_viewer_migration") }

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
    ValidateViewerIdPresenceChecks.new.exec_migration(@connection, :up)
  end

  def states
    names = [ "core_sessions_viewer_id_not_blank", "core_exports_viewer_id_not_blank",
             "core_idempotency_keys_viewer_id_not_blank" ].map { |name| @connection.quote(name) }.join(", ")
    @connection.select_rows("SELECT conname, convalidated FROM pg_constraint WHERE conname IN (#{names})").to_h
  end

  it "pins the table-to-constraint mapping" do
    expect(ValidateViewerIdPresenceChecks::CHECKS).to eq(
      core_sessions: "core_sessions_viewer_id_not_blank",
      core_exports: "core_exports_viewer_id_not_blank",
      core_idempotency_keys: "core_idempotency_keys_viewer_id_not_blank"
    )
  end

  it "keeps a legacy session constraint NOT VALID with a notice and still refuses new blank ids" do
    stub_const("ValidateViewerIdPresenceChecks::CHECKS", { core_sessions: "core_sessions_viewer_id_not_blank" })
    @connection.execute("INSERT INTO core_sessions (viewer_id) VALUES ('')")
    quietly { add_constraints }

    expect { validate_constraints }
      .to output(
        /core_sessions: keeping core_sessions_viewer_id_not_blank NOT VALID.*ALTER TABLE core_sessions VALIDATE CONSTRAINT core_sessions_viewer_id_not_blank/m
      ).to_stdout
    expect(states).to include("core_sessions_viewer_id_not_blank" => false)

    expect { @connection.execute("INSERT INTO core_sessions (viewer_id) VALUES ('')") }
      .to raise_error(ActiveRecord::StatementInvalid, /core_sessions_viewer_id_not_blank/)

    @connection.execute("DELETE FROM core_sessions")
    @connection.execute("ALTER TABLE core_sessions VALIDATE CONSTRAINT core_sessions_viewer_id_not_blank")
    expect(states).to include("core_sessions_viewer_id_not_blank" => true)
  end

  it "keeps a legacy idempotency-key constraint NOT VALID with a notice" do
    stub_const("ValidateViewerIdPresenceChecks::CHECKS",
               { core_idempotency_keys: "core_idempotency_keys_viewer_id_not_blank" })
    @connection.execute("INSERT INTO core_idempotency_keys (viewer_id) VALUES ('')")
    quietly { add_constraints }

    expect { validate_constraints }
      .to output(/core_idempotency_keys: keeping core_idempotency_keys_viewer_id_not_blank NOT VALID/m)
      .to_stdout
    expect(states).to include("core_idempotency_keys_viewer_id_not_blank" => false)
  end

  it "validates a clean table in one pass without a legacy row" do
    stub_const("ValidateViewerIdPresenceChecks::CHECKS", { core_exports: "core_exports_viewer_id_not_blank" })
    quietly { add_constraints }
    quietly { validate_constraints }

    expect(states).to include("core_exports_viewer_id_not_blank" => true)
  end

  def quietly
    original = $stdout
    $stdout = StringIO.new
    yield
  ensure
    $stdout = original
  end
end
