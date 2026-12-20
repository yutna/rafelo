# frozen_string_literal: true

module Rafelo
  module Core
    class SessionRefresher
      # Leave time after the bounded refresh call to write the successor token
      # before the claim can go stale and another caller may take it over.
      CLAIM_MARGIN_SECONDS = 1.0

      def initialize(session:, gateway:, timeout:, wait: 10.0, force: false, deadline:)
        @session = session
        @gateway = gateway
        @timeout = timeout
        @wait = wait
        @force = force
        @deadline = deadline
      end

      def call
        raise ApplicationError.new("upstream.timeout") if @deadline.expired?
        return @session.access_token if !@force && fresh? && !@session.grants_stale?

        claimed_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        version = @session.claim_refresh!(timeout: @timeout)
        if version
          refresh_winner(version, claimed_at)
        else
          wait_for_winner
        end
      end

      private

      def fresh?
        @session.access_expires_at && @session.access_expires_at > 60.seconds.from_now
      end

      # The winner's refresh call may not outlive its claim: the earlier of the
      # caller's deadline and the monotonic time from just before the claim
      # UPDATE plus the refresh timeout minus a margin. The UPDATE's database
      # now() is never earlier, so the call ends before the claim goes stale
      # whatever either wall clock says.
      def refresh_deadline(claimed_at)
        claim_remaining = (claimed_at + @timeout.to_f) - Process.clock_gettime(Process::CLOCK_MONOTONIC) - CLAIM_MARGIN_SECONDS
        remaining = [ @deadline.remaining, claim_remaining ].min
        raise ApplicationError.new("upstream.timeout") unless remaining.positive?

        RequestDeadline.new(remaining)
      end

      def refresh_winner(version, claimed_at)
        previous_token = @session.access_token
        generation = @session.grants_generation
        result = @gateway.refresh(refresh_token: @session.refresh_token, deadline: refresh_deadline(claimed_at))
        completed = @session.complete_refresh!(
          version: version,
          access_token: result.access_token,
          refresh_token: result.refresh_token,
          access_expires_at: result.access_expires_at
        )
        if completed
          @session.replace_grants!(result.grants, generation: generation)
          Metrics.token_refresh(success: true)
          return result.access_token
        end

        wait_for_token(previous_token)
      rescue ActiveRecord::RecordNotFound
        raise ApplicationError.new("auth.expired")
      rescue StandardError
        Metrics.token_refresh(success: false)
        @session.fail_refresh!(version: version)
        raise
      end

      def wait_for_winner
        wait_for_token(@session.access_token)
      end

      def wait_for_token(original)
        ActiveSupport::Notifications.instrument("session_refresh.wait", session_id: @session.id)
        wait_deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + @wait
        loop do
          raise ApplicationError.new("upstream.timeout") if @deadline.expired?

          begin
            @session.reload
          rescue ActiveRecord::RecordNotFound
            raise ApplicationError.new("auth.expired")
          end

          return @session.access_token if @session.access_token != original
          raise ApplicationError.new("upstream.unavailable") if @session.refreshing_since.nil?
          raise ApplicationError.new("upstream.unavailable") if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= wait_deadline

          sleep 0.05
        end
      end
    end
  end
end
