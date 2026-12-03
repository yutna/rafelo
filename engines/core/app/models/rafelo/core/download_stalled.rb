# frozen_string_literal: true

module Rafelo
  module Core
    # A download stopped waiting past the request deadline. Two paths raise it,
    # both a local pace condition rather than an upstream failure (BE-05,
    # BE-16, BE-18):
    #
    # - The viewer stopped draining the chunk queue: the producer's enqueue
    #   times out and it throws out of the upstream call, so the breaker
    #   records neither a failure nor a success.
    # - No first chunk arrived: the consumer's wait times out on the controller
    #   thread and the controller kills the producer, so the interrupted call
    #   records no breaker outcome either. The request is still recorded as a
    #   timeout at the edge.
    class DownloadStalled < ApplicationError
      def initialize
        super("upstream.timeout")
      end
    end
  end
end
