# frozen_string_literal: true

class ValidateViewerIdPresenceChecks < ActiveRecord::Migration[8.1]
  CHECKS = {
    core_sessions: "core_sessions_viewer_id_not_blank",
    core_exports: "core_exports_viewer_id_not_blank",
    core_idempotency_keys: "core_idempotency_keys_viewer_id_not_blank"
  }.freeze

  def up
    prepare_session_timeouts
    CHECKS.each do |table, name|
      validate_or_keep_not_valid(table, name)
    end
  end

  def down
    CHECKS.each do |table, name|
      remove_check_constraint table, name: name
      add_check_constraint table, "viewer_id <> ''", name: name, validate: false
    end
  end

  private

  # StrongMigrations sets its session timeouts on the first migration method
  # call and remembers that it did; trigger that call before any savepoint so
  # rolling back a rescued CheckViolation cannot discard the SETs.
  def prepare_session_timeouts
    select_value("SELECT 1")
  end

  # One validation pass per table under one savepoint: a legacy row that
  # violates the check leaves the constraint NOT VALID instead of aborting the
  # upgrade, while the table scan stays on the one statement and a timeout or
  # any other failure is not swallowed.
  def validate_or_keep_not_valid(table, name)
    connection.transaction(requires_new: true) do
      validate_check_constraint table, name: name
    end
  rescue ActiveRecord::CheckViolation
    say "#{table}: keeping #{name} NOT VALID; existing rows have a blank viewer_id. " \
        "Clean them, then run ALTER TABLE #{table} VALIDATE CONSTRAINT #{name}."
  end
end
