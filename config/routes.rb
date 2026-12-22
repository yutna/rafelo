Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  post "core/client_errors", to: "core/client_errors#create"
  post "core/csp_reports", to: "rafelo/core/csp_reports#create"
  get "core/ready", to: "core/ready#show"
  get "core/metrics", to: "core/metrics#show"
  get "core/exports/:signed_id", to: "rafelo/core/export_files#show", as: :core_export_file

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  scope ":locale", locale: Rafelo::Core::Locales.route_constraint do
    Rafelo::Core::Modules.each do |mod|
      mount mod.engine => mod.path, as: mod.route_name
      mod.legacy_paths.each do |old_prefix, target_path|
        get "#{old_prefix}(/*rest)", to: Rafelo::Core::LegacyRedirect.new(mod, target_path)
      end
    end

    get "sign_in", to: "sessions#new"
    post "sign_in", to: "sessions#create"
    delete "sign_out", to: "sessions#destroy"
    delete "sign_out_everywhere", to: "sessions#destroy_all"

    if Rails.env.test?
      require Rails.root.join("engines/core/spec/dummy_engine/lib/dummy_engine")
      mount DummyEngine::Engine => "/dummy", as: :dummy
      mount DummyEngine::Engine => "/dummy_other", as: :dummy_other
    end

    root "home#show"

    if Rails.env.local?
      get "component_catalog", to: "component_catalog#index"
    end
  end
end
