# frozen_string_literal: true

module Rafelo
  module Core
    # The reporting service boundary. A real deployment replaces this with its
    # vendor client; the default writes the allow-listed report as one JSON
    # line and never includes the exception message or any request data.
    #
    # This is the one owner of the report allow-list: ErrorReporter slices the
    # client or server fields, and the boundary slices the union (OPS-03).
    class ReportingService
      CONTEXT_KEYS = %w[code request_id trace_id release partition database_role rows].freeze
      CLIENT_KEYS = %w[message stack page path release request_id trace_id].freeze
      CLIENT_SOURCE = "client_error"
      PROCESS_KEYS = %w[host pid role].freeze
      ALLOWED_KEYS = (CONTEXT_KEYS + CLIENT_KEYS + PROCESS_KEYS).uniq.freeze

      def self.capture(error, handled:, severity:, context:)
        allowed = context.to_h.stringify_keys.slice(*ALLOWED_KEYS)
        Rails.logger.info(
          {
            event: "error_report",
            handled: handled,
            severity: severity,
            context: allowed
          }.to_json
        )
      end
    end
  end
end
