# frozen_string_literal: true

require "json"
require "pathname"
require "rails_helper"

RSpec.describe "config/vite.json" do
  it "watches every engine's frontend folder so a local e2e build is redone (ES5)" do
    config = JSON.parse(Rails.root.join("config/vite.json").read)
    patterns = config.dig("all", "watchAdditionalPaths")
    expect(patterns).to be_an(Array)
    expect(patterns).not_to be_empty

    engine_frontends = Dir[Rails.root.join("engines/*/app/frontend")].map do |folder|
      Pathname.new(folder).relative_path_from(Rails.root).to_s
    end
    expect(engine_frontends).not_to be_empty

    engine_frontends.each do |folder|
      matched = patterns.any? do |pattern|
        Dir[Rails.root.join(pattern).to_s].any? do |path|
          path.start_with?("#{Rails.root.join(folder)}/")
        end
      end
      expect(matched).to be(true), "#{folder} is not covered by watchAdditionalPaths"
    end
  end
end
