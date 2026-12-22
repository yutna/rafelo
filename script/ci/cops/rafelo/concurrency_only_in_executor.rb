# frozen_string_literal: true

module RuboCop
  module Cop
    module Rafelo
      # Concurrency primitives live behind the one executor (BE-16, TS-07).
      class ConcurrencyOnlyInExecutor < Base
        MSG = "Rafelo/ConcurrencyOnlyInExecutor: use Rafelo::Core::Executor; only it and " \
              "the kernel's bounded primitives may use concurrency (BE-16)."

        # Kernel files that own a bounded primitive, plus the e2e fixture
        # upstream (test tooling): one exact path each, so a new use is a
        # reviewable change to this list.
        ALLOWED_FILES = %w[
          engines/core/app/controllers/rafelo/core/download_controller.rb
          engines/core/app/models/rafelo/core/asset_version.rb
          engines/core/app/models/rafelo/core/bulkhead.rb
          engines/core/app/models/rafelo/core/call_budget.rb
          engines/core/app/models/rafelo/core/executor.rb
          engines/core/app/models/rafelo/core/metrics.rb
          engines/core/app/models/rafelo/core/release.rb
          engines/core/app/models/rafelo/core/upstream_client.rb
          engines/core/app/models/rafelo/core/upstream_connection_pool.rb
          script/ci/e2e_upstream.ru
        ].freeze
        RAW_CONSTANTS = %w[Mutex ConditionVariable Queue SizedQueue].freeze
        THREAD_METHODS = %w[new start fork].freeze

        def on_const(node)
          name = Matching.const_name(node)
          return unless name&.start_with?("Concurrent::") || raw_primitive?(name)
          return if allowed_file?

          add_offense(node)
        end

        def on_send(node)
          return unless Matching.const_name(node.receiver) == "Thread"
          return unless THREAD_METHODS.include?(Matching.method_name(node))
          return if allowed_file?

          add_offense(node)
        end
        alias on_csend on_send

        private

        def raw_primitive?(name)
          name && (RAW_CONSTANTS.include?(name) || name.match?(/\AThread::(Mutex|ConditionVariable|Queue|SizedQueue)\z/))
        end

        def allowed_file?
          return true if Matching.spec_file?(processed_source.file_path)

          expanded = File.expand_path(processed_source.file_path)
          ALLOWED_FILES.any? { |file| expanded == File.expand_path(file) }
        end
      end
    end
  end
end
