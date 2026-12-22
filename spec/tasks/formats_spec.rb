require "rails_helper"
require "rake"
require "tmpdir"
require "fileutils"
require "json"
require "open3"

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

  def prepare_root(version: "0.0.1", tags: [], shallow: false)
    source = latest_fixture
    Dir.mktmpdir("rafelo-formats-") do |dir|
      root = Pathname.new(dir)
      File.write(root.join("VERSION"), "#{version}\n")
      FileUtils.mkdir_p(root.join("spec/fixtures/formats/v#{version}"))
      allow(Rails).to receive(:root).and_return(root)
      allow(Rails.application).to receive(:eager_load!)
      allow(Open3).to receive(:capture2)
        .with("git", "-C", root.to_s, "tag", "--list", "v*")
        .and_return([ tags.map { |tag| "v#{tag}\n" }.join, double(success?: true) ])
      allow(Open3).to receive(:capture2)
        .with("git", "-C", root.to_s, "rev-parse", "--is-shallow-repository")
        .and_return([ shallow ? "true\n" : "false\n", double(success?: true) ])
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

      expect { run_task("formats:dump") }.not_to raise_error

      names = JSON.parse(root.join("spec/fixtures/formats/v0.0.1/jobs.json").read)
        .map { |row| row["job_class"] }
      expect(names).to eq([ "ActiveFixtureJob" ])
      expect { run_task("formats:check") }.not_to raise_error
    end
  end

  it "requires N-2, not the oldest tag, and fails when the N-2 folder is deleted" do
    prepare_root(version: "0.1.4", tags: %w[0.1.1 0.1.2 0.1.3 0.1.4]) do |root, source|
      write_job(root, "active_fixture_job", ACTIVE_JOB)
      %w[v0.1.2 v0.1.3 v0.1.4].each do |name|
        folder = root.join("spec/fixtures/formats", name)
        FileUtils.mkdir_p(folder)
        copy_fixture_files(source, folder)
        File.write(folder.join("jobs.json"), JSON.pretty_generate([ job_row(ActiveFixtureJob) ]))
      end

      expect { run_task("formats:check") }.not_to raise_error
      expect(root.join("spec/fixtures/formats/v0.1.1")).not_to exist

      FileUtils.rm_rf(root.join("spec/fixtures/formats/v0.1.2"))
      expect { run_task("formats:check") }
        .to raise_error(SystemExit, /missing N-2 fixtures for v0.1.2/)
        .and output(/missing N-2 fixtures for v0.1.2/).to_stderr
    end
  end

  it "requires the N-1 fixture folder and fails when it is deleted" do
    prepare_root(version: "0.1.4", tags: %w[0.1.1 0.1.2 0.1.3 0.1.4]) do |root, source|
      write_job(root, "active_fixture_job", ACTIVE_JOB)
      %w[v0.1.2 v0.1.3 v0.1.4].each do |name|
        folder = root.join("spec/fixtures/formats", name)
        FileUtils.mkdir_p(folder)
        copy_fixture_files(source, folder)
        File.write(folder.join("jobs.json"), JSON.pretty_generate([ job_row(ActiveFixtureJob) ]))
      end

      expect { run_task("formats:check") }.not_to raise_error

      FileUtils.rm_rf(root.join("spec/fixtures/formats/v0.1.3"))
      expect { run_task("formats:check") }
        .to raise_error(SystemExit, /missing N-1 fixtures for v0.1.3/)
        .and output(/missing N-1 fixtures for v0.1.3/).to_stderr
    end
  end

  it "fails a shallow clone that cannot prove the N-2 window" do
    prepare_root(version: "0.2.0", tags: %w[0.1.0], shallow: true) do |_root, _source|
      expect { run_task("formats:check") }
        .to raise_error(SystemExit, /shallow clone.*fetch-depth: 0/)
        .and output(/shallow clone.*fetch-depth: 0/).to_stderr
    end
  end

  it "fails a shallow clone even when two prior release tags are visible" do
    prepare_root(version: "0.3.0", tags: %w[0.1.0 0.2.0], shallow: true) do |_root, _source|
      expect { run_task("formats:check") }
        .to raise_error(SystemExit, /shallow clone.*fetch-depth: 0/)
        .and output(/shallow clone.*fetch-depth: 0/).to_stderr
    end
  end

  it "does not read tags for the first release, even in a shallow clone" do
    prepare_root(version: "0.1.0", tags: [], shallow: true) do |root, source|
      write_job(root, "active_fixture_job", ACTIVE_JOB)
      folder = root.join("spec/fixtures/formats/v0.1.0")
      copy_fixture_files(source, folder)
      File.write(folder.join("jobs.json"), JSON.pretty_generate([ job_row(ActiveFixtureJob) ]))

      expect(Open3).not_to receive(:capture2)
      expect { run_task("formats:check") }.not_to raise_error
    end
  end

  it "fails a tag-less repository beyond the first release instead of skipping the N-2 window" do
    prepare_root(version: "0.2.0", tags: []) do |_root, _source|
      expect { run_task("formats:check") }
        .to raise_error(SystemExit, /no release tags are visible for v0\.2\.0/)
        .and output(/no release tags are visible for v0\.2\.0/).to_stderr
    end
  end

  it "warns when fewer than two prior release tags are visible beyond the first release" do
    prepare_root(version: "0.2.0", tags: %w[0.1.0]) do |root, source|
      write_job(root, "active_fixture_job", ACTIVE_JOB)
      %w[v0.1.0 v0.2.0].each do |name|
        folder = root.join("spec/fixtures/formats", name)
        FileUtils.mkdir_p(folder)
        copy_fixture_files(source, folder)
        File.write(folder.join("jobs.json"), JSON.pretty_generate([ job_row(ActiveFixtureJob) ]))
      end

      expect { run_task("formats:check") }.not_to raise_error
      expect { run_task("formats:check") }
        .to output(/fewer than two prior release tags are visible for v0\.2\.0/).to_stderr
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

      expect(RetiredFixtureJob).to receive(:deserialize).and_call_original
      expect { run_task("formats:check") }.not_to raise_error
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
