require "rails_helper"

RSpec.describe Rafelo::Core::AuthGateway do
  let(:gateway) do
    described_class.new(
      budget: Rafelo::Core::CallBudget.new(
        api: 3, refresh_limits: { api: 3 }, deadline: Rafelo::Core::RequestDeadline.new(30)
      ),
      request_id: "request-1",
      trace_id: "trace-1"
    )
  end

  it "keeps a v0.23.0 app-owned controller budget without a deadline working" do
    legacy_budget = Rafelo::Core::CallBudget.new(api: 3)
    legacy_gateway = described_class.new(budget: legacy_budget, request_id: "request-1", trace_id: "trace-1")
    stub_request(:post, "http://localhost:4000/auth/sign_in")
      .to_return(status: 200, body: "not-json")

    expect { legacy_gateway.sign_in(email: "ada@example.test", password: "secret") }
      .to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("unexpected") }
  end

  it "maps malformed sign-in JSON to the unexpected catalog error" do
    stub_request(:post, "http://localhost:4000/auth/sign_in")
      .to_return(status: 200, body: "not-json")

    expect { gateway.sign_in(email: "ada@example.test", password: "secret") }
      .to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("unexpected") }
  end

  it "passes the budget deadline to the refresh client" do
    budget = Rafelo::Core::CallBudget.new(
      api: 3, refresh_limits: { api: 3 }, deadline: Rafelo::Core::RequestDeadline.new(30)
    )
    deadline_gateway = described_class.new(budget: budget, request_id: "request-1", trace_id: "trace-1")
    stub_request(:post, "http://localhost:4000/auth/refresh")
      .to_return(status: 200, body: "not-json")
    allow(Rafelo::Core::UpstreamClient).to receive(:for).and_call_original

    expect { deadline_gateway.refresh(refresh_token: "old-refresh") }
      .to raise_error(Rafelo::Core::ApplicationError)

    expect(Rafelo::Core::UpstreamClient).to have_received(:for)
      .with(:api, hash_including(deadline: budget.deadline))
  end

  it "passes an explicit refresh deadline to the refresh client" do
    claim_deadline = Rafelo::Core::RequestDeadline.new(5)
    stub_request(:post, "http://localhost:4000/auth/refresh")
      .to_return(status: 200, body: "not-json")
    allow(Rafelo::Core::UpstreamClient).to receive(:for).and_call_original

    expect { gateway.refresh(refresh_token: "old-refresh", deadline: claim_deadline) }
      .to raise_error(Rafelo::Core::ApplicationError)

    expect(Rafelo::Core::UpstreamClient).to have_received(:for)
      .with(:api, hash_including(deadline: claim_deadline))
  end

  it "maps malformed refresh JSON to the unexpected catalog error" do
    stub_request(:post, "http://localhost:4000/auth/refresh")
      .to_return(status: 200, body: "not-json")

    expect { gateway.refresh(refresh_token: "old-refresh") }
      .to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("unexpected") }
  end

  def auth_response(overrides = {})
    {
      viewer: { id: 7, name: "Ada" },
      access_token: "access-secret",
      refresh_token: "refresh-secret",
      expires_in: 300,
      grants: [ "billing:invoice:read" ]
    }.merge(overrides).to_json
  end

  it "fails closed when a sign-in answer has no viewer id" do
    stub_request(:post, "http://localhost:4000/auth/sign_in")
      .to_return(status: 200, body: auth_response(viewer: { name: "Ada" }), headers: { "Content-Type" => "application/json" })

    expect { gateway.sign_in(email: "ada@example.test", password: "secret") }
      .to raise_error(Rafelo::Core::ApplicationError) do |error|
        expect(error.code).to eq("unexpected")
        expect(error.message).to include("viewer id")
      end
  end

  it "fails closed when a sign-in answer has a null viewer id" do
    stub_request(:post, "http://localhost:4000/auth/sign_in")
      .to_return(
        status: 200,
        body: auth_response(viewer: { id: nil, name: "Ada" }),
        headers: { "Content-Type" => "application/json" }
      )

    expect { gateway.sign_in(email: "ada@example.test", password: "secret") }
      .to raise_error(Rafelo::Core::ApplicationError) { |error| expect(error.code).to eq("unexpected") }
  end

  it "fails closed when a refresh answer has no viewer id" do
    stub_request(:post, "http://localhost:4000/auth/refresh")
      .to_return(status: 200, body: auth_response(viewer: {}), headers: { "Content-Type" => "application/json" })

    expect { gateway.refresh(refresh_token: "old-refresh") }
      .to raise_error(Rafelo::Core::ApplicationError) do |error|
        expect(error.code).to eq("unexpected")
        expect(error.message).to include("viewer id")
      end
  end
end
