# frozen_string_literal: true

# TS-02: Prosopite scans every example (spec/rails_helper.rb). A request spec
# that makes several requests would count one request's query as another
# request's N+1, which is a false positive: each request is its own unit. This
# wrapper scans every request on its own and fails it on an N+1 of its own.
module ProsopiteRequests
  %i[get post patch put delete head process].each do |verb|
    define_method(verb) do |*args, **options, &block|
      prosopite_request { super(*args, **options, &block) }
    end
  end

  private

  def prosopite_request
    return yield if RSpec.current_example&.metadata&.[](:prosopite) == false

    result = nil
    queries = Prosopite.n_plus_one_queries { result = yield }
    raise Prosopite::NPlusOneQueriesError, queries.flat_map { |notification| notification[:queries] }.join("\n") if queries.any?

    result
  end
end

module ProsopiteAssertions
  # Runs one unit (a job, a fixture lookup) in its own scan so a repeated
  # query across units is not counted as one unit's N+1.
  def expect_no_n_plus_one_queries
    result = nil
    queries = Prosopite.n_plus_one_queries { result = yield }
    expect(queries).to be_empty, queries.inspect
    result
  end
end

RSpec.configure do |config|
  config.include ProsopiteRequests, type: :request
  config.include ProsopiteAssertions
end
