# frozen_string_literal: true

module Rafelo
  module Core
    # Builds the shared props every Inertia response carries beside the page's
    # five keys. `trace` is an always-prop and is shared separately by the base
    # controller so a partial reload keeps this response's ids (CT-01).
    class SharedProps
      def initialize(context:, request_path:)
        @context = context
        @request_path = request_path
      end

      def to_h
        {
          auth: auth,
          app: app,
          nav: nav
        }
      end

      def trace
        {
          requestId: @context.request_id.to_s,
          traceId: @context.trace_id.to_s.presence || @context.request_id.to_s
        }
      end

      private

      def auth
        viewer = @context.viewer
        return { viewer: nil } unless viewer

        {
          viewer: {
            id: viewer.id.to_s,
            name: viewer.respond_to?(:name) ? viewer.name.to_s : ""
          }
        }
      end

      def app
        {
          name: Rails.application.class.module_parent_name,
          locale: @context.locale.to_s,
          locales: Locales.available,
          localeHrefs: @context.urls.locale_hrefs(@request_path),
          homeHref: @context.urls.app_path("/#{@context.locale}"),
          signInHref: @context.urls.app_path("/#{@context.locale}/sign_in"),
          timeZone: Time.zone.tzinfo.name
        }
      end

      def nav
        permissions = @context.permissions || PermissionSet.new([])
        Modules.all.select do |entry|
          next false if entry.flag && !@context.flags.fetch(entry.flag, false)
          next false unless @context.urls.mounted?(entry.key)
          next false unless entry.root_route?

          permissions.reads_any?(entry.permission_prefixes)
        end.map do |entry|
          {
            key: entry.key.to_s,
            label: I18n.t(entry.nav[:label_key], default: entry.key.to_s),
            path: nav_path(entry),
            icon: entry.nav[:icon].to_s,
            current: current_module?(entry)
          }
        end
      end

      def nav_path(entry)
        @context.urls.route(entry.key, :root)
      end

      def current_module?(entry)
        path = nav_path(entry)
        @request_path == path || @request_path.start_with?("#{path.chomp('/')}/")
      end
    end
  end
end
