# frozen_string_literal: true

require "rails_helper"
require "open3"

RSpec.describe "script/ops/restore_drill" do
  script = Rails.root.join("script/ops/restore_drill").to_s
  base_env = { "PATH" => ENV.fetch("PATH") }

  def run_drill(script, env)
    Open3.capture2e(env, script, unsetenv_others: true)
  end

  it "requires the scratch database URL" do
    output, status = run_drill(script, base_env)

    expect(status.exitstatus).to eq(1)
    expect(output).to include("set RESTORE_DATABASE_URL")
  end

  it "requires the recovery point" do
    output, status = run_drill(script, base_env.merge("RESTORE_DATABASE_URL" => "postgres://scratch/acme"))

    expect(status.exitstatus).to eq(1)
    expect(output).to include("set RESTORE_RECOVERY_POINT")
  end

  it "requires RAILS_ENV" do
    output, status = run_drill(
      script,
      base_env.merge(
        "RESTORE_DATABASE_URL" => "postgres://scratch/acme",
        "RESTORE_RECOVERY_POINT" => "2026-11-13 22:39:25.268097+00"
      )
    )

    expect(status.exitstatus).to eq(1)
    expect(output).to include("set RAILS_ENV=production")
  end

  %w[test development].each do |environment|
    it "rejects RAILS_ENV=#{environment}" do
      output, status = run_drill(
        script,
        base_env.merge(
          "RESTORE_DATABASE_URL" => "postgres://scratch/acme",
          "RESTORE_RECOVERY_POINT" => "2026-11-13 22:39:25.268097+00",
          "RAILS_ENV" => environment,
          "RESTORE_EXPECTED_ROLE" => "acme_migrator"
        )
      )

      expect(status.exitstatus).to eq(1)
      expect(output).to include("RAILS_ENV must be production, got #{environment}")
    end
  end

  it "requires the role the drill must connect as" do
    output, status = run_drill(
      script,
      base_env.merge(
        "RESTORE_DATABASE_URL" => "postgres://scratch/acme",
        "RESTORE_RECOVERY_POINT" => "2026-11-13 22:39:25.268097+00",
        "RAILS_ENV" => "production"
      )
    )

    expect(status.exitstatus).to eq(1)
    expect(output).to include("set RESTORE_EXPECTED_ROLE")
  end
end
