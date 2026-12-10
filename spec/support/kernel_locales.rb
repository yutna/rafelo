# Kernel specs ship to adopters, whose config/locales.yml is their own. A spec
# under spec/core must test the kernel rule, not the app's configured locale
# list or segment pattern, so every core example gets one canonical locale
# configuration (ARCH-07, CT-08, TS-01). An example that exercises another
# configuration stubs `Locales.configuration` itself.
#
# A core example that enters the router is the exception: the route
# constraints, the locale middleware, and I18n were wired from the app's real
# configuration at boot, so a request must use that configuration and a locale
# segment its routes accept (see spec/core/page_matchers_spec.rb).
RSpec.configure do |config|
  config.define_derived_metadata(file_path: %r{/spec/core/}) do |metadata|
    metadata[:kernel_locales] = metadata[:type] != :request
  end

  config.before(:each, :kernel_locales) do
    allow(Rafelo::Core::Locales).to receive(:configuration).and_return(
      "available" => %w[en th],
      "default" => "en",
      "segment_pattern" => "[a-z]{2}",
    )
    # `I18n.with_locale` enforces the configured list through
    # `config.available_locales_set`, which is cached; stub the config object
    # rather than the module so the canonical set is what the rule sees.
    allow(I18n.config).to receive_messages(
      available_locales: %i[en th],
      available_locales_set: Set.new(%i[en th]).merge(%w[en th]),
      default_locale: :en,
    )
    # `config.locale` is memoized at boot from the app's default; start each
    # example in the canonical default and put the app's value back afterwards.
    @kernel_locale = I18n.locale
    I18n.locale = :en
  end

  config.after(:each, :kernel_locales) do
    I18n.locale = @kernel_locale
  end
end
