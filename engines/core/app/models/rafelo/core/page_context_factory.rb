# frozen_string_literal: true

module Rafelo
  module Core
    class PageContextFactory
      # Viewer, permissions, and session id come from the one session (BE-01,
      # BE-04). Without a session the viewer and id are nil and the permission
      # set is empty, so a prop object never has to guard for nil permissions.
      #
      # v0.59.0 removed the explicit `viewer:`, `permissions:`, and
      # `session_id:` keywords. Keep accepting them for one release, but
      # ignore them: the session is the only source, so an adopter cannot pass
      # a permission set that disagrees with it. #1048.
      def self.build(session: nil, viewer: nil, permissions: nil, session_id: nil,
                     trace_id: nil, flags:, locale:, request_id:, urls:)
        if [ viewer, permissions, session_id ].any? { |value| !value.nil? }
          Rails.deprecator.warn(
            "PageContextFactory.build viewer:, permissions:, and session_id: are ignored; " \
            "pass session: instead (the keywords leave in v0.61.0)"
          )
        end

        PageContext.new(
          viewer: session&.viewer,
          permissions: session ? session.permission_set : PermissionSet.new([]),
          flags: flags,
          locale: locale,
          request_id: request_id,
          trace_id: trace_id,
          session_id: session&.id,
          urls: urls
        )
      end
    end
  end
end
