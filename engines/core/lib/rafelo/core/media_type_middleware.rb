# frozen_string_literal: true

module Rafelo
  module Core
    # SEC-04: a malformed Accept or Content-Type raises
    # ActionDispatch::Http::MimeNegotiation::InvalidType in Rails' own
    # negotiation (params wrapping, instrumentation) before any controller
    # callback, so it becomes an unhandled 406 and never reaches the JSON
    # media check. Drop only the malformed header and let the request keep its
    # normal behaviour: an unauthenticated page request still redirects, and a
    # JSON caller still gets its JSON error.
    class MediaTypeMiddleware
      def initialize(app)
        @app = app
      end

      def call(env)
        sanitize_accept!(env)
        sanitize_content_type!(env)
        @app.call(env)
      end

      private

      def sanitize_accept!(env)
        header = env["HTTP_ACCEPT"].to_s
        return if header.strip.empty?

        Mime::Type.parse(header)
      rescue Mime::Type::InvalidMimeType
        env.delete("HTTP_ACCEPT")
      end

      def sanitize_content_type!(env)
        header = env["CONTENT_TYPE"].to_s
        return if header.strip.empty?

        Mime::Type.lookup(header.split(";", 2).first.to_s.strip)
      rescue Mime::Type::InvalidMimeType
        env.delete("CONTENT_TYPE")
      end
    end
  end
end
