require "rails_helper"

# Runs the operator-facing role script for real against a throwaway database,
# so the grants and ownership transfer are proved by PostgreSQL, not by
# matching strings in the SQL file (OPS-06, OPS-08).
RSpec.describe "Database role script", :database_roles,
               if: DatabaseRoleSpecs.available?("rafelo_roles") do
  let(:password) { "drill-password" }

  let(:scratch) { ScratchDatabase.new("rafelo_roles") }
  let(:roles) { %w[acme_runtime acme_migrator] }

  before do
    scratch.create!
    @created = true
    @connection = scratch.connect
    @connection.exec(<<~SQL)
      CREATE TABLE core_audits (
        id bigserial PRIMARY KEY,
        occurred_at timestamp(6) without time zone NOT NULL,
        event character varying NOT NULL,
        outcome character varying NOT NULL,
        target character varying,
        viewer_id character varying,
        request_id character varying,
        trace_id character varying,
        ip character varying,
        user_agent_family character varying,
        created_at timestamp(6) without time zone NOT NULL,
        format_version integer DEFAULT 1 NOT NULL
      );
      CREATE TABLE core_audit_events (id bigserial PRIMARY KEY);
      CREATE TABLE core_audit_events_2026_11 (id bigserial PRIMARY KEY);
      CREATE TABLE core_sessions (id bigserial PRIMARY KEY);
    SQL
  end

  after do
    if @created
      @connection&.close unless @connection&.finished?
      scratch.drop!
      scratch.drop_roles!(roles)
      scratch.close
    end
  end

  it "creates both roles and hands existing tables to the migration role" do
    run_script

    expect(role?("acme_runtime")).to be(true)
    expect(role?("acme_migrator")).to be(true)
    expect(owner("core_audits")).to eq("acme_migrator")
    expect(owner("core_sessions")).to eq("acme_migrator")
    expect(owner("core_audits_id_seq")).to eq("acme_migrator")
  end

  it "keeps every audit table append-only for the runtime role" do
    run_script

    %w[core_audits core_audit_events core_audit_events_2026_11].each do |table|
      expect(privilege(table, "SELECT", "acme_runtime")).to be(true)
      expect(privilege(table, "INSERT", "acme_runtime")).to be(true)
      expect(privilege(table, "UPDATE", "acme_runtime")).to be(false)
      expect(privilege(table, "DELETE", "acme_runtime")).to be(false)
      expect(privilege(table, "TRUNCATE", "acme_runtime")).to be(false)
    end

    expect(privilege("core_sessions", "UPDATE", "acme_runtime")).to be(true)
  end

  it "grants the runtime role DML on tables the migration role creates later" do
    run_script
    @connection.exec("SET ROLE acme_migrator")
    @connection.exec("CREATE TABLE later_table (id bigserial PRIMARY KEY)")
    @connection.exec("RESET ROLE")

    expect(privilege("later_table", "UPDATE", "acme_runtime")).to be(true)
    expect(sequence_privilege("later_table_id_seq", "USAGE", "acme_runtime")).to be(true)
  end

  it "is re-runnable without changing the result" do
    run_script
    expect { run_script }.not_to raise_error
    expect(owner("core_audits")).to eq("acme_migrator")
    expect(privilege("core_audits", "UPDATE", "acme_runtime")).to be(false)
  end

  it "removes CREATE on schema public from PUBLIC and the runtime role" do
    @connection.exec("GRANT CREATE ON SCHEMA public TO PUBLIC")
    run_script
    expect(schema_privilege("acme_runtime", "CREATE")).to be(false)

    @connection.exec("GRANT CREATE ON SCHEMA public TO PUBLIC")
    @connection.exec("GRANT CREATE ON SCHEMA public TO acme_runtime")
    expect { run_script }.not_to raise_error
    expect(schema_privilege("acme_runtime", "CREATE")).to be(false)
  end

  it "resets elevated attributes and every role membership" do
    @connection.exec("CREATE ROLE acme_runtime SUPERUSER CREATEDB CREATEROLE REPLICATION LOGIN")
    @connection.exec("CREATE ROLE acme_migrator CREATEROLE LOGIN")
    @connection.exec("GRANT acme_migrator TO acme_runtime")
    @connection.exec("GRANT pg_read_all_data TO acme_runtime")
    @connection.exec("GRANT pg_execute_server_program TO acme_runtime")
    @connection.exec("GRANT pg_read_all_data TO acme_migrator")

    run_script

    %w[acme_runtime acme_migrator].each do |name|
      ROLE_ATTRIBUTES.each do |attribute|
        expect(role_attribute(name, attribute)).to be(false)
      end
      expect(role_memberships(name)).to be_empty
    end
  end

  it "moves a database owned by the runtime role to the migration role" do
    @connection.exec("CREATE ROLE acme_runtime LOGIN")
    @connection.exec("ALTER DATABASE #{scratch.name} OWNER TO acme_runtime")

    run_script

    expect(database_owner).to eq("acme_migrator")
  end

  def run_script
    script = File.read(Rails.root.join("script/ops/database_roles.sql"))

    @connection.exec(
      script
        .gsub(":'runtime_password'", @connection.escape_literal(password))
        .gsub(":'migration_password'", @connection.escape_literal(password))
    )
  end

  def role?(name)
    @connection.exec_params("SELECT 1 FROM pg_roles WHERE rolname = $1", [ name ]).ntuples.positive?
  end

  ROLE_ATTRIBUTES = %w[rolsuper rolcreatedb rolcreaterole rolreplication rolbypassrls].freeze

  def role_attribute(name, attribute)
    raise ArgumentError, attribute unless ROLE_ATTRIBUTES.include?(attribute)

    @connection.exec_params(
      "SELECT #{attribute} FROM pg_roles WHERE rolname = $1",
      [ name ]
    ).getvalue(0, 0) == "t"
  end

  def role_memberships(name)
    @connection.exec_params(<<~SQL, [ name ]).column_values(0)
      SELECT r.rolname
      FROM pg_auth_members m
      JOIN pg_roles r ON r.oid = m.roleid
      WHERE m.member = $1::regrole
    SQL
  end

  def database_owner
    @connection.exec_params(
      "SELECT pg_get_userbyid(datdba) FROM pg_database WHERE datname = $1",
      [ scratch.name ]
    ).getvalue(0, 0)
  end

  def owner(relation)
    @connection.exec_params(<<~SQL, [ relation ]).getvalue(0, 0)
      SELECT pg_get_userbyid(c.relowner)
      FROM pg_class c
      WHERE c.relname = $1
    SQL
  end

  def privilege(table, privilege, role)
    @connection.exec_params(
      "SELECT has_table_privilege($1, $2, $3)",
      [ role, table, privilege ]
    ).getvalue(0, 0) == "t"
  end

  def sequence_privilege(sequence, privilege, role)
    @connection.exec_params(
      "SELECT has_sequence_privilege($1, $2, $3)",
      [ role, sequence, privilege ]
    ).getvalue(0, 0) == "t"
  end

  def schema_privilege(role, privilege)
    @connection.exec_params(
      "SELECT has_schema_privilege($1, 'public', $2)",
      [ role, privilege ]
    ).getvalue(0, 0) == "t"
  end
end
