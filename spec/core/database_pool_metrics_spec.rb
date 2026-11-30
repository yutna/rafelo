# frozen_string_literal: true

require "rails_helper"

RSpec.describe Rafelo::Core::DatabasePoolMetrics do
  def pool_class(delay: nil, error: nil)
    Class.new do
      define_method(:checkout) do
        sleep(delay) if delay
        raise error if error

        :connection
      end
    end
  end

  before { Rafelo::Core::Metrics.reset! }

  it "is installed on the ActiveRecord connection pool once" do
    described_class.install!
    described_class.install!

    ancestors = ActiveRecord::Base.connection_pool.class.ancestors
    expect(ancestors.count(described_class)).to eq(1)
  end

  it "records a fast checkout at the bottom of the histogram" do
    klass = pool_class
    klass.prepend(described_class)

    expect(klass.new.checkout).to eq(:connection)

    histogram = Rafelo::Core::Metrics.snapshot.database_pool_wait
    expect(histogram[:count]).to eq(1)
    expect(histogram[:sum]).to be_positive
    expect(histogram[:buckets][Float::INFINITY]).to eq(1)
  end

  it "records a blocked checkout in the upper buckets" do
    klass = pool_class(delay: 0.02)
    klass.prepend(described_class)

    klass.new.checkout

    histogram = Rafelo::Core::Metrics.snapshot.database_pool_wait
    expect(histogram[:buckets][0.01]).to eq(0)
    expect(histogram[:buckets][0.025]).to eq(1)
  end

  it "records a checkout that timed out, because it waited too" do
    klass = pool_class(error: ActiveRecord::ConnectionTimeoutError)
    klass.prepend(described_class)

    expect { klass.new.checkout }.to raise_error(ActiveRecord::ConnectionTimeoutError)

    histogram = Rafelo::Core::Metrics.snapshot.database_pool_wait
    expect(histogram[:count]).to eq(1)
    expect(histogram[:buckets][Float::INFINITY]).to eq(1)
  end
end
