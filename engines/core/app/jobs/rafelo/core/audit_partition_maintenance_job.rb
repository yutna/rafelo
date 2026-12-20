# frozen_string_literal: true

module Rafelo
  module Core
    # Creates upcoming monthly partitions, alerts when the DEFAULT partition
    # catches rows, and drops partitions past the audit retention (OPS-07,
    # OPS-08). Production runs this hourly; development and test ensure
    # partitions at boot.
    class AuditPartitionMaintenanceJob < BaseJob
      queue_as :default

      def perform
        partitions = AuditPartitions.new
        partitions.ensure!(
          months_ahead: Rails.application.config.x.audit.partition_months_ahead,
          restrict_role: Rails.application.config.x.database.runtime_role
        )
        partitions.alert_default!
        partitions.drop_old_partitions!
      ensure
        release_migration_connection
      end

      private

      # The partition routine connects with the migration role in production;
      # the worker must not keep that backend idle between hourly runs, or the
      # image boot check sees a non-runtime connection (OPS-06, OPS-08).
      def release_migration_connection
        return unless Rails.env.production?

        MigrationRecord.connection_pool.disconnect!
      end
    end
  end
end
