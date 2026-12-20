# frozen_string_literal: true

class ValidateViewerIdPresenceChecks < ActiveRecord::Migration[8.1]
  CHECKS = {
    core_sessions: "core_sessions_viewer_id_not_blank",
    core_exports: "core_exports_viewer_id_not_blank",
    core_idempotency_keys: "core_idempotency_keys_viewer_id_not_blank"
  }.freeze

  def up
    CHECKS.each do |table, name|
      if blank_viewer_rows?(table)
        say "#{table}: keeping #{name} NOT VALID; existing rows have a blank viewer_id. " \
            "Clean them, then VALIDATE CONSTRAINT #{name}."
        next
      end
      validate_check_constraint table, name: name
    end
  end

  def down
    CHECKS.each do |table, name|
      remove_check_constraint table, name: name
      add_check_constraint table, "viewer_id <> ''", name: name, validate: false
    end
  end

  private

  def blank_viewer_rows?(table)
    connection.select_value("SELECT EXISTS (SELECT 1 FROM #{table} WHERE viewer_id = '')")
  end
end
