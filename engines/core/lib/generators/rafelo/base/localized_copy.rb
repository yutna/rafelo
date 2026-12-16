# frozen_string_literal: true

module Rafelo
  module Generators
    # CT-08: generated copy in a non-default locale carries the [<locale>]
    # placeholder so untranslated text is obvious and the release check fails
    # until it is translated. One helper for the module and page generators.
    module LocalizedCopy
      module_function

      def call(locale, text)
        locale = locale.to_s
        return text if locale == Rafelo::Core::Locales.default.to_s

        "[#{locale}] #{text}"
      end
    end
  end
end
