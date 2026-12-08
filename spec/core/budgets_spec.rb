require "rails_helper"

RSpec.describe Rafelo::Core::Budgets do
  let(:fixture) do
    YAML.safe_load_file(Rails.root.join("spec/fixtures/budgets/two_upstreams.yml"), aliases: true)
  end

  subject(:budgets) { described_class.new(fixture) }

  describe "#validate!" do
    it "accepts a config that names every upstream in every section" do
      expect { budgets.validate!(%i[api reports]) }.not_to raise_error
    end

    it "refuses an upstream with no page budget" do
      fixture["defaults"]["upstream_calls_per_request"].delete("reports")

      expect { budgets.validate!(%i[api reports]) }
        .to raise_error(RuntimeError, /missing defaults\.upstream_calls_per_request for reports/)
    end

    it "refuses an upstream with no refresh budget" do
      fixture["defaults"]["refresh_calls_per_request"].delete("reports")

      expect { budgets.validate!(%i[api reports]) }
        .to raise_error(RuntimeError, /missing defaults\.refresh_calls_per_request for reports/)
    end

    it "refuses an upstream with no job budget" do
      fixture["jobs"]["upstream_calls_per_request"].delete("reports")

      expect { budgets.validate!(%i[api reports]) }
        .to raise_error(RuntimeError, /missing jobs.upstream_calls_per_request for reports/)
    end

    it "accepts the boot config for every upstream the app declares" do
      names = Rails.application.config.x.upstreams.keys

      expect { Rails.application.config.x.budgets.validate!(names) }.not_to raise_error
    end

    it "refuses an upstream the boot config does not declare" do
      expect { Rails.application.config.x.budgets.validate!(%i[api not_an_upstream]) }
        .to raise_error(RuntimeError, /missing defaults\.upstream_calls_per_request for not_an_upstream/)
    end

    it "refuses a zero page limit with the file, key, and upstream named" do
      fixture["defaults"]["upstream_calls_per_request"]["api"] = 0

      expect { budgets.validate!(%i[api reports]) }
        .to raise_error(RuntimeError,
                        %r{config/budgets\.yml defaults\.upstream_calls_per_request: call budget page limit for api must be a positive integer, got 0})
    end

    it "refuses a negative refresh limit with the file, key, and upstream named" do
      fixture["defaults"]["refresh_calls_per_request"]["api"] = -1

      expect { budgets.validate!(%i[api reports]) }
        .to raise_error(RuntimeError,
                        %r{config/budgets\.yml defaults\.refresh_calls_per_request: call budget refresh limit for api must be a positive integer, got -1})
    end

    it "refuses a string job limit with the file, key, and upstream named" do
      fixture["jobs"]["upstream_calls_per_request"]["api"] = "3"

      expect { budgets.validate!(%i[api reports]) }
        .to raise_error(RuntimeError,
                        %r{config/budgets\.yml jobs\.upstream_calls_per_request: call budget page limit for api must be a positive integer, got "3"})
    end

    it "refuses a section that is not a mapping" do
      fixture["defaults"]["upstream_calls_per_request"] = 3

      expect { budgets.validate!(%i[api reports]) }
        .to raise_error(RuntimeError, /upstream_calls_per_request must be a mapping/)
    end

    it "refuses a container that is not a mapping before reading it" do
      fixture["defaults"] = 3

      expect { budgets.validate!(%i[api reports]) }
        .to raise_error(RuntimeError, /config\/budgets\.yml defaults must be a mapping/)
    end

    it "refuses a jobs container that is not a mapping before reading it" do
      fixture["jobs"] = []

      expect { budgets.validate!(%i[api reports]) }
        .to raise_error(RuntimeError, /config\/budgets\.yml jobs must be a mapping/)
    end

    it "refuses an extra page upstream instead of 500ing on the first request" do
      fixture["defaults"]["upstream_calls_per_request"]["archive"] = 5

      expect { budgets.validate!(%i[api reports]) }
        .to raise_error(RuntimeError,
                        %r{config/budgets\.yml defaults\.upstream_calls_per_request: unknown call budget upstream :archive})
    end

    it "refuses an extra refresh upstream instead of 500ing on the first refresh" do
      fixture["defaults"]["refresh_calls_per_request"]["archive"] = 4

      expect { budgets.validate!(%i[api reports]) }
        .to raise_error(RuntimeError,
                        %r{config/budgets\.yml defaults\.refresh_calls_per_request: unknown call budget upstream :archive})
    end

    it "refuses an extra job upstream instead of 500ing on the first job" do
      fixture["jobs"]["upstream_calls_per_request"]["archive"] = 7

      expect { budgets.validate!(%i[api reports]) }
        .to raise_error(RuntimeError,
                        %r{config/budgets\.yml jobs\.upstream_calls_per_request: unknown call budget upstream :archive})
    end
  end

  describe "the two-upstream fixture" do
    let(:deadline) { Rafelo::Core::RequestDeadline.new(30) }
    let(:budget) do
      Rafelo::Core::CallBudget.new(
        budgets.upstream_calls, refresh_limits: budgets.refresh_calls, deadline: deadline
      )
    end

    before do
      api = Rails.application.config.x.upstreams.fetch(:api)
      allow(Rails.application.config.x).to receive(:upstreams)
        .and_return(api: api, reports: api)
    end

    it "gives each upstream its configured page limit instead of 0" do
      5.times { budget.consume!(:reports) }
      expect { budget.consume!(:reports) }
        .to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("request.throttled") }

      3.times { budget.consume!(:api) }
      expect { budget.consume!(:api) }
        .to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("request.throttled") }

      expect(budget.count(:reports)).to eq(5)
      expect(budget.count(:api)).to eq(3)
    end

    it "gives each upstream its configured refresh limit instead of the fallback 1" do
      4.times { budget.consume!(:reports, kind: :refresh) }
      expect { budget.consume!(:reports, kind: :refresh) }
        .to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("request.throttled") }

      2.times { budget.consume!(:api, kind: :refresh) }
      expect { budget.consume!(:api, kind: :refresh) }
        .to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("request.throttled") }
    end

    it "gives each upstream its configured job limit" do
      expect(budgets.job_calls).to eq("api" => 10, "reports" => 7)
    end
  end
end
