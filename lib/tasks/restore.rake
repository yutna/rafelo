# frozen_string_literal: true

namespace :rafelo do
  namespace :restore do
    desc "Empty core_sessions after a restore; run with the migration role before traffic"
    task prepare: :environment do
      unless ENV["ACME_DATABASE_ROLE"] == "migration"
        abort "rafelo:restore:prepare must run with ACME_DATABASE_ROLE=migration"
      end
      unless ENV["ACME_RESTORE_CONFIRMED"] == "1"
        abort "rafelo:restore:prepare needs ACME_RESTORE_CONFIRMED=1"
      end
      restore_url = ENV["RESTORE_DATABASE_URL"].presence
      abort "rafelo:restore:prepare needs RESTORE_DATABASE_URL" if restore_url.nil?

      expected_role = ENV["DB_MIGRATION_USER"].presence || ENV["RESTORE_EXPECTED_ROLE"].presence
      target = Rafelo::Core::RestorePreparation::ScratchTarget.url(restore_url)
      Rafelo::Core::RestorePreparation.new(target: target, expected_role: expected_role).empty_sessions!
      puts "rafelo:restore:prepare: core_sessions is empty"
    rescue Rafelo::Core::RestorePreparation::LiveDatabase => error
      abort "rafelo:restore:prepare: #{error.message}"
    end
  end
end
