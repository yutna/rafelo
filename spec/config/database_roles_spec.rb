require "rails_helper"

RSpec.describe "Database roles" do
  it "defines the runtime and migration credentials in database.yml" do
    database = File.read(Rails.root.join("config/database.yml"))

    expect(database).to include("ACME_DATABASE_ROLE")
    expect(database).to include("DB_MIGRATION_USER")
    expect(database).to include("Rails.application.credentials.dig(:database, :password)")
    expect(database).to include(":migration_password")
    expect(database).to include("primary:")
    expect(database).to include("migration:")
    expect(database).to include("database_tasks: false")
    expect(database).not_to include('ENV["DB_PASSWORD"].presence')
    expect(database).not_to include('ENV["DB_MIGRATION_PASSWORD"].presence')
  end

  it "defines the runtime and migration connection configurations" do
    require "erb"
    data = without_database_env do
      YAML.safe_load(ERB.new(File.read(Rails.root.join("config/database.yml"))).result, aliases: true)
    end
    production = data.fetch("production")

    expect(production.dig("primary", "username")).to include("acme_runtime")
    expect(production.dig("migration", "username")).to eq("acme_migrator")
    expect(production.dig("migration", "database_tasks")).to be(false)
  end

  it "gives the runtime role only INSERT and SELECT on the audit tables" do
    sql = File.read(Rails.root.join("script/ops/database_roles.sql"))

    expect(sql).to include("c.relname IN ('core_audits', 'core_audit_events')")
    expect(sql).to include("c.relname ~ '^core_audit_events_'")
    expect(sql).to include("REVOKE UPDATE, DELETE, TRUNCATE ON public.%I")
    expect(sql).to include("GRANT SELECT, INSERT ON public.%I")
    expect(sql).to include("ALTER TABLE public.%I OWNER TO acme_migrator")
  end

  it "resets elevated attributes and every role membership" do
    sql = File.read(Rails.root.join("script/ops/database_roles.sql"))

    expect(sql).to include("ALTER ROLE %I NO%s")
    expect(sql).to include("pg_auth_members")
    expect(sql).to include("REVOKE %I FROM %I")
    expect(sql).to include("ALTER DATABASE %I OWNER TO acme_migrator")
    expect(sql).to include("a superuser must remove")
    expect(sql).to include("a superuser must revoke")
  end

  it "keeps the grants restricted when a new partition is created" do
    source = File.read(Rails.root.join("engines/core/app/models/rafelo/core/audit_partitions.rb"))

    expect(source).to include("restrict_grants!")
    expect(source).to include("REVOKE UPDATE, DELETE, TRUNCATE")
    expect(source).to include("DEFAULT_TABLE")
    expect(source).to include('names << "core_audits" if @connection.table_exists?("core_audits")')
  end

  it "keeps the audit partitions out of the structure dump" do
    flags = ActiveRecord::Tasks::DatabaseTasks.structure_dump_flags

    expect(flags).to include("--exclude-table=core_audit_events_*")
  end

  # CI sets DB_USER=postgres for the test connection; this spec inspects the
  # production defaults written in config/database.yml.
  def without_database_env
    keys = %w[DB_USER DB_PASSWORD DB_MIGRATION_USER DB_MIGRATION_PASSWORD DB_NAME ACME_DATABASE_ROLE]
    saved = keys.to_h { |key| [ key, ENV.delete(key) ] }
    yield
  ensure
    saved.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end
end
