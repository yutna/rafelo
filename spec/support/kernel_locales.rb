# Kernel specs ship to adopters, whose config/locales.yml is their own. A spec
# under spec/core must test the kernel rule, not the app's configured locale
# list or segment pattern, so every core example gets one canonical locale
# configuration (ARCH-07, CT-08, TS-01). An example that exercises another
# configuration stubs `Locales.configuration` itself.
RSpec.configure do |config|
  config.define_derived_metadata(file_path: %r{/spec/core/}) do |metadata|
    metadata[:kernel_locales] = true
  end

  config.before(:each, :kernel_locales) do
    allow(Rafelo::Core::Locales).to receive(:configuration).and_return(
      "available" => %w[en th],
      "default" => "en",
      "segment_pattern" => "[a-z]{2}",
    )
  end
end
