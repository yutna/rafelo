# frozen_string_literal: true

class DefaultClaimedAtToNow < ActiveRecord::Migration[8.1]
  def change
    change_column_default :core_idempotency_keys, :claimed_at, from: nil, to: -> { "now()" }
  end
end
