# frozen_string_literal: true

# Loaded with RUBYOPT by spec/config/csp_boot_spec.rb. It removes the csp
# section from config_for(:core) before the core engine reads it, so the boot
# proves the engine's default for a config/core.yml written before the key
# existed (BE-08, SEC-05). No tracked file is changed.
ENV["BUNDLE_GEMFILE"] ||= ENV.fetch("RAILS_SEAM_GEMFILE")

require "bundler/setup"
require "rails"

module RafeloCspLessCoreSeam
  def config_for(name, env: Rails.env)
    config = super
    return config unless name == :core

    config = config.deep_dup
    config.delete(:csp)
    config
  end
end

Rails::Application.prepend(RafeloCspLessCoreSeam)
