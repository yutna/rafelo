require "rails_helper"

# TS-09: the suite's boot budget assumes bootsnap. The require lives in
# config/boot.rb, before Bundler loads the application; this spec proves both
# the source line and the loaded constant in the process that booted through
# that file.
RSpec.describe "Application boot" do
  it "requires bootsnap/setup in config/boot.rb" do
    source = File.read(Rails.root.join("config/boot.rb"))

    expect(source).to match(/^require "bootsnap\/setup"/)
  end

  it "loads Bootsnap before the application boots" do
    expect(defined?(Bootsnap)).to eq("constant")
    expect(Bootsnap::VERSION).to be_a(String)
  end
end
