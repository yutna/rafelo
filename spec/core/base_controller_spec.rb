require "rails_helper"

RSpec.describe Rafelo::Core::BaseController do
  def callback_identity(callback)
    filter = callback.filter
    return "#{callback.kind}:#{filter}" if filter.is_a?(Symbol)

    path = filter.source_location&.first.to_s
    "#{callback.kind}:#{path.split('/lib/').last || File.basename(path)}"
  end

  CORE_BEFORE_FILTERS = %i[load_session refresh_stale_grants require_viewer verify_authenticity_token].freeze

  DEFAULT_SKIP_PROFILE = { skipped: {}, skip_authorization: false, verify_authorized: true }.freeze

  EXPECTED_SKIP_PROFILES = {
    "SessionsController" => {
      skipped: {
        load_session: %w[new create],
        refresh_stale_grants: %w[new create],
        require_viewer: %w[new create]
      },
      skip_authorization: true,
      verify_authorized: true
    },
    "ComponentCatalogController" => {
      skipped: {},
      skip_authorization: true,
      verify_authorized: false
    },
    "Core::ClientErrorsController" => {
      skipped: {
        load_session: %w[create],
        refresh_stale_grants: %w[create],
        require_viewer: %w[create]
      },
      skip_authorization: true,
      verify_authorized: false
    },
    "Core::ReadyController" => {
      skipped: {
        load_session: %w[show],
        refresh_stale_grants: %w[show],
        require_viewer: %w[show]
      },
      skip_authorization: true,
      verify_authorized: false
    },
    "Core::MetricsController" => {
      skipped: {
        load_session: %w[show],
        refresh_stale_grants: %w[show],
        require_viewer: %w[show]
      },
      skip_authorization: true,
      verify_authorized: false
    },
    "Rafelo::Core::CspReportsController" => {
      skipped: {
        load_session: %w[create],
        refresh_stale_grants: %w[create],
        require_viewer: %w[create],
        verify_authenticity_token: %w[create]
      },
      skip_authorization: true,
      verify_authorized: false
    },
    "Rafelo::Core::ExportFilesController" => {
      skipped: {
        load_session: %w[show],
        refresh_stale_grants: %w[show],
        require_viewer: %w[show]
      },
      skip_authorization: true,
      verify_authorized: true
    }
  }.freeze

  def exempted_actions(controller, filter)
    callback = controller._process_action_callbacks.find { |item| item.filter == filter }
    return [] unless callback

    Array(callback.instance_variable_get(:@unless)).flat_map do |condition|
      next [] unless condition.instance_variable_get(:@conditional_key) == :only

      condition.instance_variable_get(:@actions).to_a
    end
  end

  def skip_profile(controller)
    callbacks = controller._process_action_callbacks
    before = callbacks.select { |callback| callback.kind == :before }
    after = callbacks.select { |callback| callback.kind == :after }
    skipped = CORE_BEFORE_FILTERS.to_h { |filter| [ filter, exempted_actions(controller, filter) ] }
      .reject { |_filter, actions| actions.empty? }

    {
      skipped: skipped,
      skip_authorization: before.any? { |callback| callback.filter == :skip_authorization },
      verify_authorized: after.any? { |callback| callback.filter == :verify_authorized }
    }
  end

  def controller_classes
    (ApplicationController.descendants + Rafelo::Core::BaseController.descendants).uniq
      .reject { |klass| klass.name.nil? || klass.name.start_with?("DummyEngine") }
      .sort_by(&:name)
  end

  it "pins the full resolved callback chain" do
    callbacks = ApplicationController._process_action_callbacks.map { |callback| callback_identity(callback) }

    expect(callbacks).to eq(
      [
        "before:verify_authenticity_token",
        "after:verify_same_origin_request",
        "before:inertia_rails/controller.rb",
        "after:inertia_rails/controller.rb",
        "before:action_controller/metal/allow_browser.rb",
        "before:set_response_headers",
        "before:assign_request_context",
        "around:with_locale",
        "before:underscore_param_keys",
        "before:load_session",
        "before:require_module_enabled",
        "before:refresh_stale_grants",
        "before:require_viewer",
        "after:verify_authorized"
      ]
    )
  end

  it "lists every controller that skips a core callback" do
    Rails.application.eager_load!
    profiles = controller_classes.to_h { |klass| [ klass.name, skip_profile(klass) ] }

    profiles.each do |name, profile|
      expect(profile).to eq(EXPECTED_SKIP_PROFILES.fetch(name, DEFAULT_SKIP_PROFILE)),
                        "#{name} callback skips changed: #{profile.inspect}"
    end
    expect(profiles.keys).to include(*EXPECTED_SKIP_PROFILES.keys)
  end

  it "reports a new controller that skips a core callback" do
    canary = Class.new(ApplicationController) do
      def index; end

      skip_before_action :require_viewer, only: :index
      before_action :skip_authorization
    end

    expect(skip_profile(canary)).to eq(
      skipped: { require_viewer: %w[index] },
      skip_authorization: true,
      verify_authorized: true
    )
  end

  it "builds the page context with a Urls object for the request locale" do
    controller = ApplicationController.new
    context = I18n.with_locale(:th) { controller.page_context }

    expect(context.urls).to be_a(Rafelo::Core::Urls)
    expect(context.locale).to eq(:th)
  end

  it "returns 404 for a dark module route" do
    entry = Rafelo::Core::Modules::Entry.new(
      key: :secret, engine: ->(_env) { [ 200, {}, [ "ok" ] ] }, path: "/secret",
      permission_prefixes: [ "secret" ], legacy_paths: {}, nav: {}, flag: :secret_flag
    )
    allow(Rafelo::Core::Modules).to receive(:all).and_return([ entry ])
    allow(Rafelo::Core::Flags).to receive(:enabled?).with(:secret_flag).and_return(false)
    controller = ApplicationController.new
    allow(controller).to receive(:request).and_return(double(original_fullpath: "/en/secret/items"))
    expect(Rafelo::Core::Modules).to receive(:for_controller).with(controller.class).and_return(entry)

    expect { controller.send(:require_module_enabled) }.to raise_error(ActionController::RoutingError)
  end

  it "builds a gateway with the current token provider and budget" do
    Rafelo::Core::Current.token_provider = Struct.new(:token, :service?).new("secret", false)
    controller = ApplicationController.new
    Rafelo::Core::Current.call_budget = Rafelo::Core::CallBudget.new(api: 2, deadline: controller.request_deadline)
    allow(controller).to receive(:pundit_policy_authorized?).and_return(true)
    gateway = controller.gateway(ExampleInvoicesGateway)

    expect(gateway.client).to be_a(Rafelo::Core::UpstreamClient)
    expect(gateway.budget.count(:api)).to eq(0)
    expect(gateway.budget.deadline).to be(controller.request_deadline)
    expect(controller.request_deadline).to be(controller.request_deadline)
  ensure
    Rafelo::Core::Current.token_provider = nil
    Rafelo::Core::Current.call_budget = nil
  end

  it "refuses a gateway before authorization" do
    controller = ApplicationController.new
    allow(controller).to receive(:pundit_policy_authorized?).and_return(false)

    expect { controller.gateway(ExampleInvoicesGateway) }.to raise_error(Pundit::NotAuthorizedError)
  end

  it "builds a page context through the factory" do
    urls = Rafelo::Core::Urls.new(locale: :en, router: double("router"))
    context = Rafelo::Core::PageContextFactory.build(
      session: nil,
      trace_id: nil,
      flags: { search: true },
      locale: :en,
      request_id: "request-1",
      urls: urls
    )

    expect(context.locale).to eq(:en)
    expect(context.flags).to eq(search: true)
    expect(context.urls).to be(urls)
  end
end
