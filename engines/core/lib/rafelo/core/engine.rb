# frozen_string_literal: true

require "json"
require "rails/engine"
require_relative "../../../app/models/rafelo/core/locales"
require_relative "../../../app/models/rafelo/core/upstream_config"
require_relative "../../../app/models/rafelo/core/budgets"
require_relative "../../../app/models/rafelo/core/flags"
require_relative "../../../app/models/rafelo/core/fake_upstream_app"
require_relative "../../../app/models/rafelo/core/permission_mapping"
require_relative "csp"
require_relative "downloads"

module Rafelo
  module Core
    class Engine < ::Rails::Engine
      isolate_namespace Rafelo::Core

      initializer "rafelo_core.migrations" do |app|
        app.config.paths["db/migrate"] << root.join("db/migrate")
      end

      initializer "rafelo_core.runtime" do |app|
        core_config = app.config_for(:core)
        app.config.x.executor = Data.define(:size).new(size: core_config.fetch(:executor).fetch(:size).to_i)
        app.config.x.puma_threads = core_config.fetch(:puma_threads, 3).to_i
        app.config.x.process = ActiveSupport::OrderedOptions.new
        app.config.x.process.role = core_config.fetch(:process).fetch(:role).to_s
        app.config.x.requests.upstream_deadline_seconds = 10
        app.config.x.sessions.refresh_timeout_seconds = 15
        app.config.x.sessions.idle_timeout_seconds = 30 * 60
        app.config.x.sessions.absolute_timeout_seconds = 12 * 60 * 60
        app.config.x.idempotency.retention_seconds = app.config.x.sessions.absolute_timeout_seconds + 60 * 60
        app.config.x.idempotency.stale_margin_seconds = 5
        app.config.x.jobs.upstream_deadline_seconds = 30
        app.config.x.exports.ttl_seconds = 6 * 60 * 60
        app.config.x.audit.retention_days = 365
        app.config.x.audit.partition_months_ahead = 2
        app.config.x.database.runtime_role = core_config.dig(:database, :runtime_role)
        app.config.x.sessions.touch_interval_seconds = 5 * 60
        app.config.x.downloads.max_concurrent = Rafelo::Core::Downloads.max_concurrent(core_config)
        app.config.x.downloads.idle_timeout_seconds = Rafelo::Core::Downloads.idle_timeout_seconds(core_config)
        app.config.x.downloads.max_bytes = 52_428_800
        report_only = Rafelo::Core::Csp.report_only(core_config[:csp])
        app.config.x.csp = ActiveSupport::OrderedOptions.new
        app.config.x.csp.report_only = report_only
      end

      initializer "rafelo_core.content_security_policy" do |app|
        app.config.content_security_policy do |policy|
          policy.default_src :self
          policy.font_src :self, :data
          policy.img_src :self, :data
          policy.object_src :none
          policy.script_src :self
          policy.style_src :self
          policy.connect_src :self
          policy.base_uri :self
          policy.form_action :self
          policy.frame_ancestors :none
          # Reports go to the tokenless core endpoint; the smoke job runs with
          # Report-Only and fails when one arrives (SEC-05).
          policy.report_uri "/core/csp_reports"
        end

        app.config.content_security_policy_nonce_generator = ->(_request) { SecureRandom.urlsafe_base64(16) }
        app.config.content_security_policy_nonce_directives = %w[script-src style-src]
        app.config.content_security_policy_report_only = app.config.x.csp.report_only
      end

      initializer "rafelo_core.upstreams" do |app|
        upstreams = Rafelo::Core::UpstreamConfig.load_all(app.config_for(:upstreams))
        e2e = Rails.env.local? ? app.config_for(:e2e_smoke) : {}
        app.config.x.e2e_smoke = Rails.env.local? && e2e[:smoke] == true
        overrides = Rails.env.local? ? e2e[:upstream_base_urls] : nil
        overrides = JSON.parse(overrides) if overrides.is_a?(String) && !overrides.empty?
        app.config.x.e2e_upstream_base_urls = overrides.is_a?(Hash) ? overrides : nil
        if overrides.is_a?(Hash) && overrides.any?
          upstreams = upstreams.to_h do |name, config|
            base_url = overrides[name.to_s]
            base_url ? [ name, config.with(base_url: base_url.to_s) ] : [ name, config ]
          end.freeze
        end
        app.config.x.upstreams = upstreams
        app.config.x.flags = Rafelo::Core::Flags.load(app.config_for(:flags))
        app.config.x.budgets = Rafelo::Core::Budgets.load(root: app.root)
        app.config.x.budgets.validate!(app.config.x.upstreams.keys)
        app.config.x.permission_mapping =
          Rafelo::Core::PermissionMapping.load(app.root.join("config", "permission_mapping.yml"))
      end

      # TS-03, rows EU1-EU6: a stateless upstream's fake is mounted at a
      # development-only path (SEC-12); the e2e script points its base URL at it.
      initializer "rafelo_core.e2e_fake_upstreams" do |app|
        next unless Rails.env.local?

        app.routes.append do
          overrides = app.config.x.e2e_upstream_base_urls
          names = app.config.x.upstreams.keys.map(&:to_s)
          served = if overrides.is_a?(Hash) && overrides.any?
            names.select { |name| overrides[name].to_s.include?("/core/e2e_upstreams/") }
          else
            names
          end
          next if served.empty?

          mount Rafelo::Core::FakeUpstreamApp.new(root: Rails.root, upstreams: served, all_upstreams: names) =>
            "/core/e2e_upstreams", as: :e2e_upstreams
        end
      end

      initializer "rafelo_core.locales" do |app|
        app.config.i18n.available_locales = Rafelo::Core::Locales.available.map(&:to_sym)
        app.config.i18n.default_locale = Rafelo::Core::Locales.default.to_sym
        app.config.middleware.insert_after ActionDispatch::DebugExceptions, Rafelo::Core::LocaleMiddleware
        app.config.middleware.insert_after ActionDispatch::RequestId, Rafelo::Core::TraceMiddleware
        app.config.middleware.insert_after Rafelo::Core::TraceMiddleware, Rafelo::Core::LogContextMiddleware
        app.config.middleware.insert_after Rafelo::Core::LogContextMiddleware, Rafelo::Core::BodyLimit
        app.config.middleware.insert_after Rafelo::Core::BodyLimit, Rafelo::Core::MediaTypeMiddleware
        app.config.middleware.insert_before ActionDispatch::ShowExceptions, Rafelo::Core::PermissionsPolicy
        app.config.after_initialize { Rafelo::Core::Executor.default }
        app.config.after_initialize { Rafelo::Core::Modules.validate! }
        app.config.after_routes_loaded { Rafelo::Core::Modules.validate_routes! }
        app.config.exceptions_app = ->(env) { Rafelo::Core::ExceptionsApp.call(env) }
      end
    end
  end
end
