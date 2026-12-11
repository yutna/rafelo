require "rails_helper"
require "erb"
require "yaml"

RSpec.describe "Database configuration" do
  def database_config_with(downloads)
    source = File.read(Rails.root.join("config/database.yml"))
    core = {
      "default" => {
        "executor" => { "size" => 4 },
        "downloads" => downloads
      },
      "test" => {
        "executor" => { "size" => 4 },
        "downloads" => downloads
      }
    }.to_yaml
    allow(File).to receive(:read).and_call_original
    allow(File).to receive(:read).with(Rails.root.join("config/core.yml")).and_return(core)

    ERB.new(source).result
  end

  def parsed_database_config(downloads)
    YAML.safe_load(database_config_with(downloads), aliases: true)
  end

  it "rejects a scalar downloads mapping with the core.yml reader's message" do
    expect { database_config_with("two") }
      .to raise_error(ArgumentError, /config\/core.yml downloads must be a mapping with max_concurrent/)
  end

  it "rejects a malformed max_concurrent before database.yml computes the pool" do
    expect { database_config_with({ "max_concurrent" => "two" }) }
      .to raise_error(ArgumentError, /config\/core.yml downloads.max_concurrent must be a positive integer/)
  end

  # TS-09: parallel_tests gives each worker its own database through
  # TEST_ENV_NUMBER. The ERB must append the worker number to the test
  # database name; a dropped interpolation would make workers share one
  # database and race.
  describe "the test database name" do
    around do |example|
      original = ENV["TEST_ENV_NUMBER"]
      example.run
    ensure
      if original.nil?
        ENV.delete("TEST_ENV_NUMBER")
      else
        ENV["TEST_ENV_NUMBER"] = original
      end
    end

    it "appends TEST_ENV_NUMBER for a parallel worker" do
      ENV["TEST_ENV_NUMBER"] = "7"

      expect(parsed_database_config({ "max_concurrent" => 2 })["test"]["database"]).to end_with("_test7")
    end

    it "uses the bare test database without a worker number" do
      ENV.delete("TEST_ENV_NUMBER")

      expect(parsed_database_config({ "max_concurrent" => 2 })["test"]["database"]).to end_with("_test")
    end
  end
end
