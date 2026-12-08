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

  it "rejects a scalar downloads mapping with the core.yml reader's message" do
    expect { database_config_with("two") }
      .to raise_error(ArgumentError, /config\/core.yml downloads must be a mapping with max_concurrent/)
  end

  it "rejects a malformed max_concurrent before database.yml computes the pool" do
    expect { database_config_with({ "max_concurrent" => "two" }) }
      .to raise_error(ArgumentError, /config\/core.yml downloads.max_concurrent must be a positive integer/)
  end
end
