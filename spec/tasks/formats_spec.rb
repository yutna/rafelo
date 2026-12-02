require "rails_helper"
require "rake"
require "tmpdir"
require "fileutils"
require "json"

RSpec.describe "formats tasks" do
  ACTIVE_JOB = <<~RUBY
    class ActiveFixtureJob < Rafelo::Core::BaseJob
      def perform; end
    end
  RUBY

  RETIRED_JOB = <<~RUBY
    class RetiredFixtureJob < Rafelo::Core::BaseJob
      self.retired = true

      def perform; end
    end
  RUBY

  def load_tasks!
    Rails.application.load_tasks unless Rake::Task.task_defined?("formats:dump")
  end

  def run_task(name)
    task = Rake::Task[name]
    task.reenable
    task.execute
  end

  def write_job(root, name, source)
    path = root.join("app/jobs", "#{name.underscore}.rb")
    FileUtils.mkdir_p(path.dirname)
    File.write(path, source)
    load path
  end

  def job_row(klass)
    klass.new.serialize.merge("job_class" => klass.name)
  end

  def copy_fixture_files(source, destination)
    %w[sessions.json idempotency_keys.json].each do |name|
      FileUtils.cp(source.join(name), destination.join(name))
    end
  end

  def latest_fixture
    Rails.root.glob("spec/fixtures/formats/v*").select(&:directory?)
      .max_by { |path| Gem::Version.new(path.basename.to_s.delete_prefix("v")) }
  end

  def prepare_root(version: "0.0.1")
    source = latest_fixture
    Dir.mktmpdir("rafelo-formats-") do |dir|
      root = Pathname.new(dir)
      File.write(root.join("VERSION"), "#{version}\n")
      FileUtils.mkdir_p(root.join("spec/fixtures/formats/v#{version}"))
      allow(Rails).to receive(:root).and_return(root)
      allow(Rails.application).to receive(:eager_load!)
      yield root, source
    end
  end

  after do
    %w[ActiveFixtureJob RetiredFixtureJob].each do |name|
      Object.send(:remove_const, name) if Object.const_defined?(name)
    end
  end

  before { load_tasks! }

  it "refuses a kept folder whose row format the current code cannot read" do
    prepare_root do |root, _source|
      folder = root.join("spec/fixtures/formats/v0.0.1")
      File.write(folder.join("sessions.json"), JSON.pretty_generate([ {
        "format_version" => 999,
        "token" => "fixture",
        "token_digest" => Rafelo::Core::Session.digest("fixture")
      } ]))

      expect { run_task("formats:check") }
        .to raise_error(SystemExit, /Session format 999 is not readable/)
        .and output(/Session format 999 is not readable/).to_stderr
    end
  end

  it "leaves a retired class out of a new dump and the required classes" do
    prepare_root do |root, _source|
      write_job(root, "active_fixture_job", ACTIVE_JOB)
      write_job(root, "retired_fixture_job", RETIRED_JOB)

      expect { run_task("formats:dump") }.to output(/formats: dumped .* 1 jobs/).to_stdout

      names = JSON.parse(root.join("spec/fixtures/formats/v0.0.1/jobs.json").read)
        .map { |row| row["job_class"] }
      expect(names).to eq([ "ActiveFixtureJob" ])
      expect { run_task("formats:check") }.to output(/formats: ok for v0.0.1/).to_stdout
    end
  end

  it "loads a row from an older folder that names a retired class" do
    prepare_root(version: "0.0.2") do |root, source|
      write_job(root, "active_fixture_job", ACTIVE_JOB)
      write_job(root, "retired_fixture_job", RETIRED_JOB)

      [ "v0.0.1", "v0.0.2" ].each do |name|
        folder = root.join("spec/fixtures/formats", name)
        FileUtils.mkdir_p(folder)
        copy_fixture_files(source, folder)
      end
      File.write(
        root.join("spec/fixtures/formats/v0.0.1/jobs.json"),
        JSON.pretty_generate([ job_row(RetiredFixtureJob) ])
      )
      File.write(
        root.join("spec/fixtures/formats/v0.0.2/jobs.json"),
        JSON.pretty_generate([ job_row(ActiveFixtureJob) ])
      )

      expect { run_task("formats:check") }
        .to output(/formats: ok for v0.0.1, v0.0.2/).to_stdout
    end
  end

  it "fails when a kept folder names a deleted class" do
    prepare_root(version: "0.0.2") do |root, source|
      write_job(root, "active_fixture_job", ACTIVE_JOB)

      [ "v0.0.1", "v0.0.2" ].each do |name|
        folder = root.join("spec/fixtures/formats", name)
        FileUtils.mkdir_p(folder)
        copy_fixture_files(source, folder)
      end
      File.write(
        root.join("spec/fixtures/formats/v0.0.1/jobs.json"),
        JSON.pretty_generate([ { "job_class" => "DeletedFixtureJob" } ])
      )
      File.write(
        root.join("spec/fixtures/formats/v0.0.2/jobs.json"),
        JSON.pretty_generate([ job_row(ActiveFixtureJob) ])
      )

      expect { run_task("formats:check") }
        .to raise_error(NameError, /DeletedFixtureJob/)
    end
  end
end
