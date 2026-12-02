require "rails_helper"
require "rake"
require "tmpdir"
require "fileutils"
require "json"

RSpec.describe "formats:check" do
  it "refuses a kept folder whose row format the current code cannot read" do
    Dir.mktmpdir("rafelo-formats-") do |dir|
      root = Pathname.new(dir)
      folder = root.join("spec/fixtures/formats/v0.0.1")
      FileUtils.mkdir_p(folder)
      File.write(root.join("VERSION"), "0.0.1\n")
      File.write(folder.join("sessions.json"), JSON.pretty_generate([ {
        "format_version" => 999,
        "token" => "fixture",
        "token_digest" => Rafelo::Core::Session.digest("fixture")
      } ]))

      Rails.application.load_tasks unless Rake::Task.task_defined?("formats:check")
      task = Rake::Task["formats:check"]
      task.reenable
      allow(Rails).to receive(:root).and_return(root)

      expect { task.execute }
        .to raise_error(SystemExit, /Session format 999 is not readable/)
        .and output(/Session format 999 is not readable/).to_stderr
    end
  end
end
