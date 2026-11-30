require "rails_helper"

RSpec.describe Rafelo::Core::CallBudget do
  let(:deadline) { Rafelo::Core::RequestDeadline.new(30) }

  it "takes page and refresh limits from config/budgets.yml" do
    budget = described_class.default(deadline: deadline)

    budget.consume!(:api)
    budget.consume!(:api, kind: :refresh)

    expect(budget.count(:api)).to eq(1)
    expect(budget.count(:api, kind: :refresh)).to eq(1)
    expect(budget.count(:api)).to eq(1), "a refresh must not consume a page slot"
  end

  it "gives every named upstream its configured budget, never 0" do
    budget = described_class.new({ api: 3, other: 2 }, deadline: deadline)

    expect { budget.consume!(:other) }.not_to raise_error
    expect(budget.count(:other)).to eq(1)
  end

  it "raises for a keyword that names no declared upstream instead of merging it" do
    expect do
      described_class.new(api: 3, refresh_limts: { api: 1 }, deadline: deadline)
    end.to raise_error(ArgumentError, /unknown call budget keyword :refresh_limts/)
  end

  it "keeps the v0.23.0 keyword form for a declared upstream" do
    budget = described_class.new(api: 1, deadline: deadline)

    budget.consume!(:api)
    expect(budget.count(:api)).to eq(1)
  end

  it "raises for an upstream with no page budget instead of answering 429" do
    budget = described_class.new({ api: 3 }, deadline: deadline)

    expect { budget.consume!(:other) }.to raise_error(ArgumentError, /no call budget for upstream other/)
  end

  it "raises for an upstream with no refresh budget instead of falling back to 1" do
    budget = described_class.new({ api: 3 }, deadline: deadline, refresh_limits: { other: 1 })

    expect { budget.consume!(:api, kind: :refresh) }
      .to raise_error(ArgumentError, /no refresh budget for upstream api/)
  end

  it "uses the job limit for a viewer job" do
    budget = described_class.job(deadline: deadline)

    10.times { budget.consume!(:api) }
    expect { budget.consume!(:api) }.to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("request.throttled") }
  end

  it "exposes the deadline and keeps the deprecated writer for one release" do
    budget = described_class.new({ api: 1 }, deadline: deadline)
    replacement = Rafelo::Core::RequestDeadline.new(30)

    expect(budget.deadline).to be(deadline)
    budget.deadline = replacement
    expect(budget.deadline).to be(replacement)
  end

  it "keeps the v0.50.0 controller pattern working" do
    budget = described_class.default
    request_deadline = Rafelo::Core::RequestDeadline.new(30)

    budget.deadline ||= request_deadline

    expect(budget.deadline).to be_a(Rafelo::Core::RequestDeadline)
    expect { budget.consume!(:api) }.not_to raise_error
  end

  it "requires the deadline on the positional form" do
    expect { described_class.new({ api: 1 }) }
      .to raise_error(ArgumentError, /missing keyword: :deadline/)
  end

  it "gives the v0.23.0 keyword form a fresh request deadline" do
    budget = described_class.new(api: 1)

    expect(budget.deadline).to be_a(Rafelo::Core::RequestDeadline)
    expect(budget.expired?).to be(false)
  end

  it "counts a sign-in against the page counter, not the refresh counter" do
    budget = described_class.new({ api: 1 }, deadline: deadline)

    budget.consume!(:api, kind: :auth)

    expect(budget.count(:api, kind: :auth)).to eq(1)
    expect(budget.count(:api, kind: :refresh)).to eq(0)
    expect { budget.consume!(:api) }.to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("request.throttled") }
  end

  it "raises for an unknown kind instead of treating it as a refresh" do
    budget = described_class.new({ api: 1 }, deadline: deadline)

    expect { budget.consume!(:api, kind: :session_refresh) }
      .to raise_error(ArgumentError, /unknown call budget kind :session_refresh/)
    expect { budget.count(:api, kind: :bogus) }
      .to raise_error(ArgumentError, /unknown call budget kind :bogus/)
  end
end
