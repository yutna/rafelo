require "rails_helper"

RSpec.describe Rafelo::Core::Urls do
  proxy = Class.new do
    def new_invoice_path(locale:, id:)
      "/#{locale}/billing/invoices/new?id=#{id}"
    end
  end.new

  let(:proxy) { proxy }
  let(:router) do
    Class.new do
      define_method(:billing) { proxy }
    end.new
  end
  let(:urls) { described_class.new(locale: :th, router: router) }

  it "builds a locale-prefixed path through the mounted engine proxy and records it" do
    expect(urls.route(:billing, :new_invoice, id: 7)).to eq("/th/billing/invoices/new?id=7")
    expect(urls.built).to eq([ "/th/billing/invoices/new?id=7" ])
  end

  it "rewrites the default locale segment in every locale href" do
    expect(urls.locale_hrefs("/th/orders/1")).to eq(
      [ { locale: "en", href: "/en/orders/1" }, { locale: "th", href: "/th/orders/1" } ],
    )
    expect(urls.built).to eq([ "/en/orders/1", "/th/orders/1" ])
  end

  it "rewrites a configured locale segment instead of the default shape" do
    allow(Rafelo::Core::Locales).to receive(:configuration).and_return(
      "available" => %w[en th],
      "default" => "en",
      "segment_pattern" => "[a-z]{2}-[A-Z]{2}",
    )

    expect(urls.locale_hrefs("/en-US/orders/1")).to eq(
      [ { locale: "en", href: "/en/orders/1" }, { locale: "th", href: "/th/orders/1" } ],
    )
  end

  it "rewrites a whole 3-letter locale segment when the pattern has an alternation" do
    allow(Rafelo::Core::Locales).to receive(:configuration).and_return(
      "available" => %w[en th eng],
      "default" => "en",
      "segment_pattern" => "[a-z]{2}|[a-z]{3}",
    )

    expect(urls.locale_hrefs("/eng/orders/1")).to eq(
      [
        { locale: "en", href: "/en/orders/1" },
        { locale: "th", href: "/th/orders/1" },
        { locale: "eng", href: "/eng/orders/1" }
      ],
    )
    expect(urls.built).to eq([ "/en/orders/1", "/th/orders/1", "/eng/orders/1" ])
  end

  it "builds and records a mailto link with the literal separator and encoded parts" do
    expect(urls.mailto("support@example.test", subject: "Hi there"))
      .to eq("mailto:support@example.test?subject=Hi%20there")
    expect(urls.built).to eq([ "mailto:support@example.test?subject=Hi%20there" ])

    expect(urls.mailto("support@example.test")).to eq("mailto:support@example.test")
    expect(urls.built.last).to eq("mailto:support@example.test")

    expect(urls.mailto("a+b@example.test")).to eq("mailto:a%2Bb@example.test")
  end

  it "refuses a mailto address without a local part and a domain" do
    expect { urls.mailto("support") }.to raise_error(ArgumentError, /local part and a domain/)
    expect { urls.mailto("@example.test") }.to raise_error(ArgumentError, /local part and a domain/)
    expect { urls.mailto("support@") }.to raise_error(ArgumentError, /local part and a domain/)
  end

  it "builds and records a tel link with only a leading plus and digits" do
    expect(urls.tel("+66 (81) 234-5678")).to eq("tel:+66812345678")
    expect(urls.built).to eq([ "tel:+66812345678" ])
  end

  it "refuses an empty contact target" do
    expect { urls.mailto("  ") }.to raise_error(ArgumentError, /address/)
    expect { urls.tel("( )") }.to raise_error(ArgumentError, /phone/)
  end

  it "raises on an unknown engine or route name" do
    expect { urls.route(:billing, :missing) }.to raise_error(ArgumentError, /billing\.missing/)
    expect { urls.route(:missing, :new_invoice) }.to raise_error(ArgumentError, /missing\.new_invoice/)
  end

  it "answers the mount check from a per-request cache" do
    calls = Hash.new(0)
    tracked = Object.new
    tracked.define_singleton_method(:respond_to?) do |name, *|
      calls[name] += 1
      name == :billing
    end
    urls = described_class.new(locale: :th, router: tracked)

    expect(urls.mounted?(:billing)).to be(true)
    expect(urls.mounted?(:billing)).to be(true)
    expect(urls.mounted?(:missing)).to be(false)
    expect(urls.mounted?(:missing)).to be(false)
    expect(calls).to eq(billing: 1, missing: 1)

    # A per-class or global cache would answer the next request from the
    # first one; a new instance must ask the router again (ARCH-06).
    next_request = described_class.new(locale: :th, router: tracked)
    expect(next_request.mounted?(:billing)).to be(true)
    expect(next_request.mounted?(:missing)).to be(false)
    expect(calls).to eq(billing: 2, missing: 2)
  end
end
