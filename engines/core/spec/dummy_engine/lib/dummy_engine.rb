# frozen_string_literal: true

require_relative "../app/models/dummy_engine/dummy_widgets_props"
require_relative "../app/models/dummy_engine/dummy_widget_form"
require_relative "../app/gateways/dummy_engine/invoices_gateway"
require_relative "../app/controllers/dummy_engine/widgets_controller"
require_relative "../app/controllers/dummy_engine/downloads_controller"
require_relative "../app/controllers/dummy_engine/exports_controller"

module DummyEngine
  class Engine < ::Rails::Engine
    isolate_namespace DummyEngine

    routes.draw do
      root to: "widgets#index"
      get "widgets", to: "widgets#index", as: :widgets
      get "missing_key", to: "widgets#missing_key"
      get "extra_key", to: "widgets#extra_key"
      get "denied", to: "widgets#denied"
      post "denied", to: "widgets#denied"
      get "flash", to: "widgets#set_flash"
      get "whoami", to: "widgets#whoami"
      get "expired", to: "widgets#expired"
      get "download", to: "downloads#show"
      get "download_unguarded", to: "downloads#unguarded"
      get "download_failure", to: "downloads#failure"
      get "download_overflow", to: "downloads#overflow"
      get "download_forbidden", to: "downloads#forbidden"
      get "download_many", to: "downloads#many_chunks"
      get "download_empty", to: "downloads#empty"
      get "download_streamed", to: "downloads#streamed"
      get "export/:id", to: "exports#show"
      post "widgets", to: "widgets#create"
      post "widgets/validation", to: "widgets#validation"
      post "widgets/conflict", to: "widgets#conflict"
      post "widgets/boom", to: "widgets#boom"
      get "widgets/not_found", to: "widgets#not_found"
      get "widgets/parameter_missing", to: ->(_env) { raise ActionController::ParameterMissing, :widget }
      get "widgets/upstream_forbidden", to: "widgets#upstream_forbidden"
      get "widgets/via_gateway", to: "widgets#via_gateway"
      post "widgets/upstream", to: "widgets#upstream"
      post "widgets/crash", to: "widgets#crash"
    end
  end
end
