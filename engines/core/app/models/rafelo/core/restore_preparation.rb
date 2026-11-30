# frozen_string_literal: true

require "pg"
require "uri"

module Rafelo
  module Core
    # A restored database must not bring back sessions that were revoked after
    # the recovery point (OPS-07, SEC-16). Every restore, drills included, runs
    # this with the migration role before the app takes traffic. A direct
    # RESTORE_DATABASE_URL is opened on its own, so the task cannot truncate the
    # serving database by accident.
    class RestorePreparation
      class LiveDatabase < StandardError; end

      # The one restore target. A URL is the only production entry point; the
      # test factory keeps the plain connection available to unit tests without
      # letting production code skip the live-target and role checks (OPS-07).
      # The `url:` keyword is a one-release bridge for app-owned rake tasks
      # written against the pre-v0.54.0 constructor (ARCH-09, CT-05).
      class ScratchTarget
        attr_reader :url, :connection

        def self.url(url)
          raise ArgumentError, "a restore URL is required" if url.blank?

          new(url: url)
        end

        def self.for_test(connection)
          unless Rails.env.test?
            raise ArgumentError, "ScratchTarget.for_test is only available in the test environment"
          end
          raise ArgumentError, "a test connection is required" if connection.nil?

          new(connection: connection)
        end

        def initialize(url: nil, connection: nil)
          @url = url
          @connection = connection
        end
        private_class_method :new
      end

      def initialize(target: nil, url: nil, connection: nil, expected_role: nil)
        if connection
          raise ArgumentError, "a direct connection is for tests only; pass target: ScratchTarget.for_test(connection)"
        end

        target ||= ScratchTarget.url(url) if url.present?
        raise ArgumentError, "a restore target is required" unless target.is_a?(ScratchTarget)

        @target = target
        @expected_role = expected_role
      end

      def empty_sessions!
        if @target.url.present?
          with_restore_connection(@target.url) do |connection|
            refuse_live_database!(connection)
            refuse_wrong_role!(connection)
            connection.exec("TRUNCATE TABLE core_sessions")
          end
        else
          @target.connection.execute("TRUNCATE TABLE core_sessions")
        end
      end

      private

      def refuse_live_database!(connection)
        unless same_database?(connection_identity(connection), live_identity)
          return
        end

        raise LiveDatabase, "RESTORE_DATABASE_URL points at the live database; use a scratch target"
      end

      def refuse_wrong_role!(connection)
        expected = @expected_role.to_s
        return if expected.blank?

        current = connection.exec("SELECT current_user").getvalue(0, 0)
        return if current == expected

        raise LiveDatabase, "RESTORE_DATABASE_URL must connect as #{expected}, not #{current}"
      end

      def connection_identity(connection)
        row = connection.exec(<<~SQL).first
          SELECT current_database() AS database,
                 (SELECT oid FROM pg_database WHERE datname = current_database()) AS database_oid,
                 extract(epoch from pg_postmaster_start_time())::text AS started_at
        SQL
        {
          database: row.fetch("database"),
          database_oid: row.fetch("database_oid").to_s,
          started_at: row.fetch("started_at")
        }
      end

      def live_identity
        row = ActiveRecord::Base.connection.select_one(<<~SQL)
          SELECT current_database() AS database,
                 (SELECT oid FROM pg_database WHERE datname = current_database()) AS database_oid,
                 extract(epoch from pg_postmaster_start_time())::text AS started_at
        SQL
        {
          database: row.fetch("database"),
          database_oid: row.fetch("database_oid").to_s,
          started_at: row.fetch("started_at")
        }
      end

      def same_database?(target, live)
        target == live
      end

      def with_restore_connection(url)
        connection = PG.connect(url)
        yield connection
      ensure
        connection&.close
      end
    end
  end
end
