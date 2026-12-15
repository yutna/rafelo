require "rails_helper"

RSpec.describe Rafelo::Core::ProgressDeadline do
  let(:now) { [ 0.0 ] }

  def deadline(idle:, max:)
    described_class.new(idle_seconds: idle, max_seconds: max, clock: -> { now[0] })
  end

  it "resets the idle limit on progress but never the absolute cap" do
    remaining = deadline(idle: 0.5, max: 2)

    now[0] = 0.4
    expect(remaining.remaining).to be_within(1e-9).of(0.1)
    remaining.touch!
    expect(remaining.remaining).to be_within(1e-9).of(0.5)

    now[0] = 1.9
    remaining.touch!
    expect(remaining.remaining).to be_within(1e-9).of(0.1)
    now[0] = 2.0
    expect(remaining).to be_expired
    expect(remaining.remaining).to eq(0.0)
  end

  it "expires when no progress arrives for the idle limit" do
    remaining = deadline(idle: 0.5, max: 10)

    now[0] = 0.5
    expect(remaining).to be_expired
  end

  it "rejects non-positive bounds" do
    expect { deadline(idle: 0, max: 2) }.to raise_error(ArgumentError)
    expect { deadline(idle: 1, max: 0) }.to raise_error(ArgumentError)
  end
end
