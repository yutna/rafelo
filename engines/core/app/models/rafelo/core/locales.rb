# frozen_string_literal: true

require "yaml"

module Rafelo
  module Core
    module Locales
      module_function

      def configuration
        @configuration ||= YAML.load_file(Rails.root.join("config", "locales.yml"))
      end

      def available
        configuration.fetch("available").map(&:to_s)
      end

      def default
        configuration.fetch("default").to_s
      end

      def segment_pattern
        configuration.fetch("segment_pattern")
      end

      def available?(value)
        available.include?(value.to_s)
      end

      # The configured pattern is a regexp, not an atom: group it before
      # anchoring, so a top-level alternation cannot bind the anchors to one
      # alternative (ARCH-07: the whole segment matches the pattern).
      def segment_matcher
        Regexp.new("\\A(?:#{segment_pattern})\\z")
      end

      def locale_segment?(value)
        value.to_s.match?(segment_matcher)
      end

      # Rails rejects anchor characters in routing requirements, so the
      # middleware's locale_segment? (the anchored segment_matcher) is the
      # whole-segment gate; the constraint only has to accept the segment.
      def route_constraint
        Regexp.new("(?:#{segment_pattern})")
      end

      # The configured locale segment at the start of a path, used to rewrite
      # a path to another locale (Urls#locale_hrefs). Anchored to the first
      # segment only, so everything after it stays as it was.
      def segment_regexp
        Regexp.new("\\A/(?:#{segment_pattern})(?=/|\\z)")
      end
    end
  end
end
