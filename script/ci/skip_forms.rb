# frozen_string_literal: true

require "json"

# TS-05: the one skip-form list, script/ci/skip_forms.json, read by the Ruby
# scanner (script/ci/skips), the local ESLint rule (rafelo/skip-needs-issue)
# and the skip-count ratchet (script/ci/ratchet_counts.rb).
# script/ci/skip_forms_canary proves each one reads it.
module SkipForms
  PATH = File.join(__dir__, "skip_forms.json")

  module_function

  def patterns
    @patterns ||= JSON.parse(File.read(PATH))
                      .fetch("forms")
                      .map do |form|
                        options = 0
                        flags = form.fetch("flags", "")
                        options |= Regexp::IGNORECASE if flags.include?("i")
                        options |= Regexp::MULTILINE if flags.include?("m")
                        Regexp.new(form.fetch("source"), options)
                      end
                      .freeze
  end
end
