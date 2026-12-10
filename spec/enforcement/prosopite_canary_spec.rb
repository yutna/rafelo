# frozen_string_literal: true

require "rails_helper"

# TS-02: a loop that loads one local row per query must raise through
# Prosopite, and the same rows loaded in one query must not. The metadata
# opt-out needs no issue under spec/enforcement/ (TS-05); each example scans
# its own block.
RSpec.describe "Prosopite N+1 canary" do
  describe "a loop with one query per row", prosopite: false do
    it "raises NPlusOneQueriesError" do
      ids = 3.times.map do
        Rafelo::Core::AuditEvent.create!(
          event: "prosopite_canary",
          outcome: "success",
          occurred_at: Time.current,
          created_at: Time.current
        ).id
      end

      expect do
        Prosopite.scan do
          ids.each { |id| Rafelo::Core::AuditEvent.find(id) }
        end
      end.to raise_error(Prosopite::NPlusOneQueriesError)
    end

    it "does not report the same rows loaded in one query" do
      ids = 3.times.map do
        Rafelo::Core::AuditEvent.create!(
          event: "prosopite_canary",
          outcome: "success",
          occurred_at: Time.current,
          created_at: Time.current
        ).id
      end

      expect do
        Prosopite.scan { Rafelo::Core::AuditEvent.where(id: ids).load }
      end.not_to raise_error
    end
  end

  it "scans an example without prosopite: false" do
    expect(Prosopite.scan?).to be(true)
  end

  describe "request specs", type: :request do
    it "does not count one request's query as another request's N+1" do
      30.times do
        get "/core/ready"
        expect(response).to have_http_status(:ok)
      end
    end
  end
end
