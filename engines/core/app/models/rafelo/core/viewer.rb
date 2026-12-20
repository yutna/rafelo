# frozen_string_literal: true

module Rafelo
  module Core
    # The viewer identity. Every consumer keys sessions, exports, idempotency
    # claims and viewer caches on the id, so a blank id is an invariant
    # violation rather than a value (BE-17, SEC-01, OOP-03).
    Viewer = Data.define(:id, :name) do
      def initialize(*args, **kwargs)
        id, name = arguments_from(args, kwargs)
        id = id.to_s
        raise ArgumentError, "viewer id must not be blank" if id.strip.empty?

        super(id: id, name: name)
      end

      private

      def arguments_from(args, kwargs)
        if kwargs.any?
          raise ArgumentError, "wrong number of arguments" if args.any?

          unknown = kwargs.keys - %i[id name]
          raise ArgumentError, "unknown keyword: #{unknown.first.inspect}" if unknown.any?
          raise ArgumentError, "missing keyword: :id" unless kwargs.key?(:id)
          raise ArgumentError, "missing keyword: :name" unless kwargs.key?(:name)

          [ kwargs[:id], kwargs[:name] ]
        else
          raise ArgumentError, "wrong number of arguments (given #{args.length}, expected 2)" unless args.length == 2

          args
        end
      end
    end
  end
end
