# frozen_string_literal: true

Rails.application.config.after_initialize do
  Rafelo::Core::Metrics.install!
  Rafelo::Core::DatabasePoolMetrics.install!
end
