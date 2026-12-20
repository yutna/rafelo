# frozen_string_literal: true

module Rafelo
  module Core
    class AuthGateway
      Result = Data.define(:viewer, :access_token, :refresh_token, :access_expires_at, :grants)

      def initialize(budget:, request_id:, trace_id:, trace_sampled: false)
        @budget = budget
        # A v0.23.0 adopter's app-owned sessions controller builds its budget
        # without a deadline; CallBudget gives that legacy call a fresh request
        # deadline, and a nil budget gets the same here.
        @deadline = budget&.deadline ||
                    RequestDeadline.new(Rails.application.config.x.requests.upstream_deadline_seconds)
        @request_id = request_id
        @trace_id = trace_id
        @trace_sampled = trace_sampled
      end

      def refresh(refresh_token:, deadline: @deadline)
        client = client_for_refresh(deadline: deadline)
        payload = parse_json(
          client.post(
            "auth/refresh",
            body: { refresh_token: refresh_token }.to_json,
            headers: { "Content-Type" => "application/json" }
          ).body
        )
        result(payload)
      end

      def sign_in(email:, password:)
        client = UpstreamClient.for(
          :api,
          config: Rails.application.config.x.upstreams.fetch(:api),
          token_provider: NullTokenProvider.new,
          budget: @budget,
          request_id: @request_id,
          trace_id: @trace_id,
          trace_sampled: @trace_sampled,
          deadline: @deadline,
          kind: :auth,
          gateway: self.class.name
        )
        payload = parse_json(
          client.post(
            "auth/sign_in",
            body: { email: email, password: password }.to_json,
            headers: { "Content-Type" => "application/json" }
          ).body
        )
        result(payload)
      end

      private

      def parse_json(body)
        JSON.parse(body.to_s)
      rescue JSON::ParserError, TypeError
        raise ApplicationError.new("unexpected", "Upstream returned malformed JSON")
      end

      def client_for_refresh(deadline: @deadline)
        UpstreamClient.for(
          :api,
          config: Rails.application.config.x.upstreams.fetch(:api),
          token_provider: NullTokenProvider.new,
          budget: @budget,
          request_id: @request_id,
          trace_id: @trace_id,
          trace_sampled: @trace_sampled,
          deadline: deadline,
          kind: :refresh,
          gateway: self.class.name
        )
      end

      def result(payload)
        Result.new(
          viewer: build_viewer(payload),
          access_token: payload.fetch("access_token"),
          refresh_token: payload.fetch("refresh_token"),
          access_expires_at: Time.current + payload.fetch("expires_in").to_i.seconds,
          grants: Array(payload["grants"])
        )
      rescue KeyError, TypeError, NoMethodError
        raise ApplicationError.new("unexpected", "Upstream returned malformed JSON")
      end

      def build_viewer(payload)
        Viewer.new(id: payload.dig("viewer", "id"), name: payload.dig("viewer", "name"))
      rescue ArgumentError
        raise ApplicationError.new("unexpected", "Upstream returned no viewer id")
      end
    end
  end
end
