# frozen_string_literal: true

module Rafelo
  module ExampleOrders
    # BE-18: the authorized download action for an export this module queued.
    # Core's action checks the record belongs to the viewer, then answers 303
    # to a short-lived signed URL; the signed URL never reaches props.
    class OrdersExportsController < Rafelo::Core::ExportsController
    end
  end
end
