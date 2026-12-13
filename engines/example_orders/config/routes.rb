# frozen_string_literal: true

Rafelo::ExampleOrders::Engine.routes.draw do
  resources :orders, only: %i[index show new create edit update]
  post "orders/export", to: "orders#export", as: :export_orders
  get "orders/exports/:id", to: "orders_exports#show", as: :order_export
  root to: "orders#index"
end
