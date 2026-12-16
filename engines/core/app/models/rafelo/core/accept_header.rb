# frozen_string_literal: true

module Rafelo
  module Core
    # SEC-04: one reading of the Accept header. The middleware removes only the
    # entries Rails' negotiation cannot parse and keeps the rest, and the
    # representation check reads the client's preferred concrete type and its
    # quality from the same parse. A q parameter is found case-insensitively
    # anywhere in the entry's parameters.
    class AcceptHeader
      ENV_KEY = "rafelo.accept_header"

      # Rails' own entry splitter (actionpack 8.1) splits on commas outside a
      # quoted parameter value, so the middleware and Mime::Type.parse share
      # one reading of the header grammar. It lives on the singleton class.
      ACCEPT_ENTRY = Mime::Type.singleton_class::ACCEPT_HEADER_REGEXP
      PARAMETER = Regexp.new(Mime::Type::MIME_PARAMETER)
      QUALITY_PARAMETER = /\A\s*;\s*(?<name>#{Mime::Type::MIME_NAME})(?:=(?<value>#{Mime::Type::MIME_PARAMETER_VALUE}))?\z/

      HTML_MEDIA_TYPES = %w[text/html application/xhtml+xml].freeze

      Entry = Data.define(:media_type, :quality, :position, :raw) do
        def wildcard?
          media_type.include?("*")
        end

        def json?
          return false if wildcard?

          AcceptHeader.json_media_type?(media_type)
        end
      end

      def self.from(request)
        request.get_header(ENV_KEY) || parse(request.headers["Accept"].to_s)
      end

      def self.parse(header)
        header = header.to_s
        return new([]) unless header.valid_encoding?

        entries = header.scan(ACCEPT_ENTRY).filter_map.with_index do |raw, position|
          parse_entry(raw, position)
        end
        new(entries)
      rescue ArgumentError, Encoding::CompatibilityError
        new([])
      end

      def self.json_media_type?(mime)
        return false if mime.blank?
        return true if mime.respond_to?(:json?) && mime.json?

        media_type = mime.to_s.downcase.split(";", 2).first.to_s.strip
        media_type == "application/json" || media_type.end_with?("+json")
      end

      def self.html_media_type?(media_type)
        media_type = media_type.to_s.downcase.split(";", 2).first.to_s.strip
        HTML_MEDIA_TYPES.include?(media_type)
      end

      def self.parse_entry(raw, position)
        entry = raw.strip
        media_type = entry.split(";", 2).first.to_s.strip
        return nil if media_type.empty?

        Mime::Type.parse(entry)
        Entry.new(media_type: media_type, quality: quality_from(entry), position: position, raw: entry)
      rescue Mime::Type::InvalidMimeType, ArgumentError
        nil
      end
      private_class_method :parse_entry

      def self.quality_from(entry)
        parameter = entry.scan(PARAMETER).find do |candidate|
          match = QUALITY_PARAMETER.match(candidate)
          match && match[:name].casecmp?("q")
        end
        return 1.0 unless parameter

        value = QUALITY_PARAMETER.match(parameter)[:value].to_s
        value = value[1..-2] if value.start_with?('"') && value.end_with?('"')
        quality = Float(value, exception: false)
        quality && quality.finite? && quality.between?(0.0, 1.0) ? quality : 0.0
      end
      private_class_method :quality_from

      def initialize(entries)
        @entries = entries.freeze
      end

      def empty?
        @entries.empty?
      end

      def to_header
        @entries.map(&:raw).join(", ")
      end

      def preferred_json?
        preferred = preferred_entry
        preferred.present? && preferred.json?
      end

      # The most preferred concrete media type, or nil when no concrete type
      # is accepted. A refused entry (q<=0) and a wildcard never win; when an
      # HTML type shares the highest quality, the error page keeps HTML.
      def preferred_media_type
        acceptable = @entries.select { |entry| entry.quality > 0 && !entry.wildcard? }
        return nil if acceptable.empty?

        best_quality = acceptable.map(&:quality).max
        top = acceptable.select { |entry| entry.quality == best_quality }
        html = top.find { |entry| self.class.html_media_type?(entry.media_type) }
        (html || top.first).media_type
      end

      def preferred_html?
        self.class.html_media_type?(preferred_media_type)
      end

      private

      def preferred_entry
        @entries.reject { |entry| entry.quality <= 0 }
                .max_by { |entry| [ entry.quality, -entry.position ] }
      end
    end
  end
end
