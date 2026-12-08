require "rails_helper"

RSpec.describe Rafelo::Core::CallBudget do
  let(:deadline) { Rafelo::Core::RequestDeadline.new(30) }

  def stub_upstreams(*names)
    api = Rails.application.config.x.upstreams.fetch(:api)
    allow(Rails.application.config.x).to receive(:upstreams).and_return(names.index_with { api })
  end

  before { stub_upstreams(:api) }

  describe "construction" do
    it "builds the default budget from config/budgets.yml and keeps the given deadline" do
      budget = described_class.default(deadline: deadline)

      expect(budget.deadline).to be(deadline)
      3.times { budget.consume!(:api) }
      expect { budget.consume!(:api) }
        .to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("request.throttled") }
      expect(budget.count(:api)).to eq(3)

      budget.consume!(:api, kind: :refresh)
      expect(budget.count(:api, kind: :refresh)).to eq(1)
    end

    it "refuses a default budget without a deadline" do
      expect { described_class.default(deadline: nil) }
        .to raise_error(ArgumentError, /missing keyword: :deadline/)
    end

    it "builds the job budget from the jobs section and keeps the given deadline" do
      budget = described_class.job(deadline: deadline)

      expect(budget.deadline).to be(deadline)
      10.times { budget.consume!(:api) }
      expect { budget.consume!(:api) }
        .to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("request.throttled") }
    end

    it "refuses a job budget without a deadline" do
      expect { described_class.job(deadline: nil) }
        .to raise_error(ArgumentError, /missing keyword: :deadline/)
    end

    it "takes the positional page limits and the deadline" do
      budget = described_class.new({ api: 2 }, deadline: deadline)

      expect(budget.deadline).to be(deadline)
      2.times { budget.consume!(:api) }
      expect { budget.consume!(:api) }
        .to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("request.throttled") }
    end

    it "requires a deadline on the positional form" do
      expect { described_class.new({ api: 1 }) }
        .to raise_error(ArgumentError, /missing keyword: :deadline/)
    end

    it "keeps the v0.23.0 keyword form with a fresh request deadline" do
      budget = described_class.new(api: 1)

      expect(budget.deadline).to be_a(Rafelo::Core::RequestDeadline)
      expect(budget.expired?).to be(false)
      budget.consume!(:api)
      expect(budget.count(:api)).to eq(1)
    end

    it "treats an explicit nil deadline on the legacy keyword form as a fresh deadline" do
      budget = described_class.new(api: 1, deadline: nil)

      expect(budget.deadline).to be_a(Rafelo::Core::RequestDeadline)
    end

    it "merges the positional and keyword page limits" do
      stub_upstreams(:api, :other)
      budget = described_class.new({ api: 1 }, other: 1, deadline: deadline)

      budget.consume!(:api)
      budget.consume!(:other)

      expect(budget.count(:api)).to eq(1)
      expect(budget.count(:other)).to eq(1)
    end

    it "keeps the deadline and has no deprecated writer" do
      budget = described_class.new({ api: 1 }, deadline: deadline)

      expect(budget.deadline).to be(deadline)
      expect(budget).not_to respond_to(:deadline=)
    end
  end

  describe "validated limits" do
    it "normalizes string keys in both shapes" do
      positional = described_class.new({ "api" => 1 }, deadline: deadline)
      keyword = described_class.new(**{ "api" => 1 }, deadline: deadline)

      expect { positional.consume!(:api) }.not_to raise_error
      expect { keyword.consume!(:api) }.not_to raise_error
    end

    it "rejects an unknown positional limit name" do
      expect { described_class.new({ api: 3, refresh_limts: { api: 1 } }, deadline: deadline) }
        .to raise_error(ArgumentError, /unknown call budget upstream :refresh_limts/)
    end

    it "rejects an unknown keyword limit name" do
      expect { described_class.new(api: 3, refresh_limts: { api: 1 }, deadline: deadline) }
        .to raise_error(ArgumentError, /unknown call budget upstream :refresh_limts/)
    end

    it "rejects a non-positive or non-integer limit in either counter" do
      [ 0, -1, "3" ].each do |value|
        expect { described_class.new({ api: value }, deadline: deadline) }
          .to raise_error(ArgumentError, /call budget page limit for api must be a positive integer/)
        expect { described_class.new({ api: 1 }, refresh_limits: { api: value }, deadline: deadline) }
          .to raise_error(ArgumentError, /call budget refresh limit for api must be a positive integer/)
      end
    end

    it "rejects a page limits argument that is not a mapping" do
      expect { described_class.new(3, deadline: deadline) }
        .to raise_error(ArgumentError, /call budget page limits must be a mapping/)
    end

    it "raises a configuration error when the upstream map is not loaded" do
      allow(Rails.application.config.x).to receive(:upstreams).and_return(nil)

      expect { described_class.new(api: 1) }
        .to raise_error(ArgumentError, /config\/upstreams.yml is not loaded/)
    end

    it "raises for an upstream with no page budget instead of answering 429" do
      stub_upstreams(:api, :other)
      budget = described_class.new({ api: 3 }, deadline: deadline)

      expect { budget.consume!(:other) }
        .to raise_error(ArgumentError, /no call budget for upstream other/)
    end

    it "raises for an upstream with no refresh budget instead of reusing the page limit" do
      budget = described_class.new({ api: 3 }, deadline: deadline)

      expect { budget.consume!(:api, kind: :refresh) }
        .to raise_error(ArgumentError, /no refresh budget for upstream api/)
    end
  end

  describe "counters" do
    it "counts a refresh separately and never against the page slot" do
      budget = described_class.new({ api: 1 }, refresh_limits: { api: 1 }, deadline: deadline)

      budget.consume!(:api)
      budget.consume!(:api, kind: :refresh)

      expect(budget.count(:api)).to eq(1)
      expect(budget.count(:api, kind: :refresh)).to eq(1)
    end

    it "counts a sign-in against the page counter, not the refresh counter" do
      budget = described_class.new({ api: 1 }, deadline: deadline)

      budget.consume!(:api, kind: :auth)

      expect(budget.count(:api, kind: :auth)).to eq(1)
      expect(budget.count(:api, kind: :refresh)).to eq(0)
      expect { budget.consume!(:api) }
        .to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("request.throttled") }
    end

    it "raises for an unknown kind instead of treating it as a refresh" do
      budget = described_class.new({ api: 1 }, deadline: deadline)

      expect { budget.consume!(:api, kind: :session_refresh) }
        .to raise_error(ArgumentError, /unknown call budget kind :session_refresh/)
      expect { budget.count(:api, kind: :bogus) }
        .to raise_error(ArgumentError, /unknown call budget kind :bogus/)
    end
  end

  describe "deadline" do
    it "accepts a monotonic time as the deadline" do
      budget = described_class.new(api: 1, deadline: Process.clock_gettime(Process::CLOCK_MONOTONIC) + 30)

      expect(budget.expired?).to be(false)
      expect { budget.consume!(:api) }.not_to raise_error
    end

    it "fails at a numeric deadline" do
      budget = described_class.new(api: 1, deadline: Process.clock_gettime(Process::CLOCK_MONOTONIC) - 1)

      expect(budget.expired?).to be(true)
      expect { budget.consume!(:api) }
        .to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("upstream.timeout") }
    end

    it "rejects a deadline that cannot be read" do
      expect { described_class.new(api: 1, deadline: "soon") }
        .to raise_error(ArgumentError, /deadline must be a RequestDeadline or a monotonic time/)
    end
  end
end
