# frozen_string_literal: true

module Rafelo
  module Core
    # SEC-04: a malformed Accept or Content-Type raises
    # ActionDispatch::Http::MimeNegotiation::InvalidType in Rails' own
    # negotiation (params wrapping, instrumentation) before any controller
    # callback, so it becomes an unhandled 406 and never reaches the JSON
    # media check. Drop only the malformed entries or header and let the
    # request keep its normal behaviour: an unauthenticated page request still
    # redirects, and a JSON caller still gets its JSON error.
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
        parsed = AcceptHeader.parse(env["HTTP_ACCEPT"].to_s)
        if parsed.empty?
          env.delete("HTTP_ACCEPT")
        else
          env["HTTP_ACCEPT"] = parsed.to_header
        end
        env[AcceptHeader::ENV_KEY] = parsed
      end

      def sanitize_content_type!(env)
        header = env["CONTENT_TYPE"].to_s
        if malformed?(header)
          env.delete("CONTENT_TYPE")
          return
        end

        Mime::Type.lookup(header.split(";", 2).first.to_s.strip)
      rescue Mime::Type::InvalidMimeType, ArgumentError
        env.delete("CONTENT_TYPE")
      end

      # A header tagged UTF-8 can carry an invalid byte sequence; every
      # String operation on it (strip included) raises ArgumentError. Treat it
      # as malformed before any parsing, and let the rescue catch a binary
      # header whose invalid bytes only fail inside Mime's own parser.
      def malformed?(header)
        !header.valid_encoding? || header.strip.empty?
      end
    end
  end
end
