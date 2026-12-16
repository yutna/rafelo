# frozen_string_literal: true

module Rafelo
  module Core
    # One server-side formatter for flash messages and exports (FE-20).
    class DateFormatter
      THAI_MONTHS = %w[
        มกราคม กุมภาพันธ์ มีนาคม เมษายน พฤษภาคม มิถุนายน
        กรกฎาคม สิงหาคม กันยายน ตุลาคม พฤศจิกายน ธันวาคม
      ].freeze

      def self.format(value, locale: I18n.locale)
        date = date_for(value)
        if locale.to_s == "th"
          "#{date.day} #{THAI_MONTHS.fetch(date.month - 1)} #{date.year + 543}"
        else
          date.strftime("%-d %B %Y")
        end
      end

      # A timestamp takes its date in the display zone (FE-14, FE-20); a
      # calendar date has no zone and stays the day it names.
      def self.date_for(value)
        return value if value.is_a?(Date) && !value.is_a?(DateTime)
        return Date.parse(value) if value.is_a?(String) && value.match?(/\A\d{4}-\d{2}-\d{2}\z/)
        return value.in_time_zone.to_date if value.is_a?(DateTime) || value.respond_to?(:in_time_zone)
        return Time.zone.parse(value).to_date if value.is_a?(String)

        value.respond_to?(:to_date) ? value.to_date : Date.parse(value.to_s)
      end
      private_class_method :date_for
    end
  end
end
