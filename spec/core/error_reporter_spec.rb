# frozen_string_literal: true

require "rails_helper"

RSpec.describe Rafelo::Core::ErrorReporter::Subscriber do
  let(:captured) { [] }

  before do
    allow(Rafelo::Core::ReportingService).to receive(:capture) do |_error, handled:, severity:, context:|
      captured << { handled: handled, severity: severity, context: context }
    end
  end

  it "uses the client allow-list only for a client-sourced report" do
    subject.report(
      StandardError.new("boom"),
      handled: true,
      severity: :error,
      context: { message: "boom", stack: "at Component", code: "must.not.leak" },
      source: Rafelo::Core::ReportingService::CLIENT_SOURCE
    )

    context = captured.last.fetch(:context)
    expect(context).to include("message" => "boom", "stack" => "at Component")
    expect(context).not_to include("code")
  end

  it "keeps the server allow-list when a server context carries a message key" do
    subject.report(
      StandardError.new("boom"),
      handled: true,
      severity: :error,
      context: { message: "must.not.leak", code: "auth.failed" }
    )

    context = captured.last.fetch(:context)
    expect(context).to include("code" => "auth.failed")
    expect(context).not_to include("message")
  end
end
