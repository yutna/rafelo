# frozen_string_literal: true

module Rafelo
  module Core
    # SEC-04: the representation a request asks for. The URL's format (a path
    # extension or the query parameter) settles it; the media headers decide
    # only when the URL names no format. The parsed request body never decides:
    # `params` merges body fields, so a JSON payload field named `format` must
    # not pick the response representation.
    class RequestedRepresentation
      def self.from(request)
        new(request)
      end

      def initialize(request)
        @request = request
      end

      def json?
        return false if inertia?

        format = url_format
        return format == "json" if format

        json_content_type? || preferred_json_accept?
      end

      # The error responder keeps the representation Rails picked before this
      # object existed, minus the body field: a page only when the URL or the
      # Accept header names HTML. A wildcard, XHR, or another media type keeps
      # the JSON error body it already received.
      def page?
        return true if inertia?
        return false if json?

        format = url_format
        return format == "html" if format
        return false if @request.xhr?
        return true if @request.headers["Accept"].to_s.strip.empty?

        first = @request.accepts.first
        first.present? && first.html?
      end

      def url_format
        @url_format ||= begin
          format = path_format || @request.query_parameters["format"].presence
          format if format.is_a?(String) && format.present?
        rescue ActionController::BadRequest
          nil
        end
      end

      private

      # The exceptions app re-dispatches the original env to the error
      # controller, whose own path parameters belong to that endpoint. The
      # original path still carries the client's extension.
      def path_format
        format = @request.path_parameters[:format].presence
        return format if format

        original = @request.get_header("action_dispatch.original_path")
        original&.match(/\.(\w+)\z/)&.captures&.first
      end

      def inertia?
        @request.headers["X-Inertia"] == "true"
      end

      # SEC-04: a structured-suffix media type (application/vnd.api+json,
      # application/ld+json) is a JSON caller even though Mime::Type#json? is
      # false for it. The whole header must parse; a comma-separated or
      # otherwise malformed Content-Type is not a JSON declaration.
      def json_content_type?
        header = @request.headers["Content-Type"].to_s.strip
        return false if header.empty?

        media_type = header.split(";", 2).first.to_s.strip.downcase
        json_media_type?(Mime::Type.lookup(media_type))
      rescue Mime::Type::InvalidMimeType
        false
      end

      # SEC-04: only the client's most preferred concrete type counts. A
      # wildcard asks for no specific representation, a q=0 entry refuses one,
      # and a vendor JSON subtype is matched case-insensitively.
      def preferred_json_accept?
        entries = Rack::Utils.q_values(@request.headers["Accept"].to_s).each_with_index
          .reject { |(value, quality), _index| value.blank? || quality.to_f <= 0 }
        return false if entries.empty?

        value, = entries.max_by { |(_value, quality), index| [ quality.to_f, -index ] }.first
        return false if value.include?("*")

        json_media_type?(value)
      end

      def json_media_type?(mime)
        return false if mime.blank?
        return true if mime.respond_to?(:json?) && mime.json?

        media_type = mime.to_s.downcase.split(";", 2).first.to_s.strip
        media_type == "application/json" || media_type.end_with?("+json")
      end
    end
  end
end
