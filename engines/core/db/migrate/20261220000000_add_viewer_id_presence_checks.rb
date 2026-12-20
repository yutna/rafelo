# frozen_string_literal: true

class AddViewerIdPresenceChecks < ActiveRecord::Migration[8.1]
  CHECKS = {
    core_sessions: "core_sessions_viewer_id_not_blank",
    core_exports: "core_exports_viewer_id_not_blank",
    core_idempotency_keys: "core_idempotency_keys_viewer_id_not_blank"
  }.freeze

  def change
    CHECKS.each do |table, name|
      add_check_constraint table, "viewer_id <> ''", name: name, validate: false
    end
  end
end
