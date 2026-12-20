require "rails_helper"

RSpec.describe "Session flow", type: :request do
  before do
    stub_upstream(:post, "/auth/sign_in", fixture: "auth/sign_in.json", base_url: "http://localhost:4000")
  end

  it "signs in, loads the viewer and signs out" do
    post "/en/sign_in", params: { email: "ada@example.test", password: "secret" }

    expect(response).to have_http_status(:see_other)
    expect(response.location).to end_with("/en")
    cookie = Array(response.headers["Set-Cookie"]).join("\n").split(";").first
    expect(Array(response.headers["Set-Cookie"]).join("\n")).to match(/httponly/i)
    expect(Array(response.headers["Set-Cookie"]).join("\n")).to match(/samesite=lax/i)
    expect(Rafelo::Core::Session.count).to eq(1)
    expect(Rafelo::Core::Session.first.permission_grants).to eq([ "billing:invoice:read" ])
    expect(Rafelo::Core::AuditEvent.where(event: "sign_in", outcome: "success").count).to eq(1)

    get "/en/dummy/whoami", headers: { "Cookie" => cookie }
    expect(response.body).to eq("7")

    get "/en", headers: { "Cookie" => cookie }
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('"message":"Rafelo"')

    delete "/en/sign_out", headers: { "Cookie" => cookie }
    expect(response).to have_http_status(:see_other)
    expect(Rafelo::Core::Session.count).to eq(0)
    expect(Rafelo::Core::AuditEvent.where(event: "sign_out", outcome: "success").count).to eq(1)
  end

  it "sets the session cookie expiry from the configured absolute lifetime" do
    config = Rails.application.config.x
    original = config.sessions.absolute_timeout_seconds
    config.sessions.absolute_timeout_seconds = 3600

    post "/en/sign_in", params: { email: "ada@example.test", password: "secret" }

    headers = Array(response.headers["Set-Cookie"]).flat_map { |value| value.split("\n") }
    cookie = headers.find { |value| value.start_with?("session_token=") }
    expires = cookie.to_s[/expires=([^;]+)/i, 1]
    session = Rafelo::Core::Session.order(:id).last
    expect(response).to have_http_status(:see_other)
    expect(expires).to be_present
    expect(Time.httpdate(expires)).to be_within(2.seconds).of(session.expires_at)
  ensure
    config.sessions.absolute_timeout_seconds = original
  end

  it "carries a return_to target into the form and back after sign-in" do
    get "/en/sign_in", params: { return_to: "/en/dummy/widgets" }
    page = JSON.parse(response.body[/<script[^>]*data-page="app"[^>]*>(.*?)<\/script>/m, 1])
    expect(page.dig("props", "data", "formHref")).to include("return_to=%2Fen%2Fdummy%2Fwidgets")

    post "/en/sign_in", params: { email: "ada@example.test", password: "secret", return_to: "/en/dummy/widgets" }

    expect(response).to have_http_status(:see_other)
    expect(response.location).to end_with("/en/dummy/widgets")
  end

  it "redirects a failed sign-in with a form error" do
    stub_upstream(:post, "/auth/sign_in", fixture: "auth/expired.json", status: 401, base_url: "http://localhost:4000")

    post "/en/sign_in", params: { email: "ada@example.test", password: "wrong" }

    expect(response).to have_http_status(:see_other)
    expect(response.location).to include("/en/sign_in")
    get response.location, headers: { "X-Inertia" => "true", "X-Inertia-Version" => Rafelo::Core::AssetVersion.call }
    expect(JSON.parse(response.body).dig("props", "errors", "base")).to eq("Email or password is incorrect.")
    expect(Rafelo::Core::AuditEvent.where(event: "sign_in", outcome: "failure").count).to eq(1)
  end

  it "keeps a validated return_to on a failed sign-in" do
    stub_upstream(:post, "/auth/sign_in", fixture: "auth/expired.json", status: 401, base_url: "http://localhost:4000")

    post "/en/sign_in", params: { email: "ada@example.test", password: "wrong", return_to: "/en/dummy/widgets" }

    expect(response).to have_http_status(:see_other)
    expect(response.location).to end_with("/en/sign_in?return_to=%2Fen%2Fdummy%2Fwidgets")
  end

  it "drops an unsafe return_to on a failed sign-in" do
    stub_upstream(:post, "/auth/sign_in", fixture: "auth/expired.json", status: 401, base_url: "http://localhost:4000")

    post "/en/sign_in", params: { email: "ada@example.test", password: "wrong", return_to: "//evil.example" }

    expect(response).to have_http_status(:see_other)
    expect(response.location).to end_with("/en/sign_in")
  end

  it "renders the shared error page when the sign-in upstream is unavailable" do
    stub_upstream(:post, "/auth/sign_in", fixture: "auth/expired.json", status: 503, base_url: "http://localhost:4000")

    post "/en/sign_in", params: { email: "ada@example.test", password: "secret" }

    expect(response).to have_http_status(:service_unavailable)
    page = JSON.parse(response.body[/<script[^>]*data-page="app"[^>]*>(.*?)<\/script>/m, 1])
    expect(page.dig("props", "data", "code")).to eq("upstream.unavailable")
    expect(Rafelo::Core::AuditEvent.where(event: "sign_in", outcome: "failure").count).to eq(0)
  end

  it "renders the unexpected error page and creates no session when the sign-in answer has no viewer id" do
    stub_request(:post, "http://localhost:4000/auth/sign_in")
      .to_return(
        status: 200,
        body: {
          viewer: { name: "Ada" },
          access_token: "access-secret",
          refresh_token: "refresh-secret",
          expires_in: 300,
          grants: [ "billing:invoice:read" ]
        }.to_json,
        headers: { "Content-Type" => "application/json" }
      )

    post "/en/sign_in", params: { email: "ada@example.test", password: "secret" }

    expect(response).to have_http_status(:internal_server_error)
    page = JSON.parse(response.body[/<script[^>]*data-page="app"[^>]*>(.*?)<\/script>/m, 1])
    expect(page.dig("props", "data", "code")).to eq("unexpected")
    expect(Rafelo::Core::Session.count).to eq(0)
    expect(Rafelo::Core::AuditEvent.where(event: "sign_in", outcome: "success").count).to eq(0)
  end

  it "renders the unexpected error page and creates no session when the sign-in viewer id is null" do
    stub_request(:post, "http://localhost:4000/auth/sign_in")
      .to_return(
        status: 200,
        body: {
          viewer: { id: nil, name: "Ada" },
          access_token: "access-secret",
          refresh_token: "refresh-secret",
          expires_in: 300,
          grants: [ "billing:invoice:read" ]
        }.to_json,
        headers: { "Content-Type" => "application/json" }
      )

    post "/en/sign_in", params: { email: "ada@example.test", password: "secret" }

    expect(response).to have_http_status(:internal_server_error)
    page = JSON.parse(response.body[/<script[^>]*data-page="app"[^>]*>(.*?)<\/script>/m, 1])
    expect(page.dig("props", "data", "code")).to eq("unexpected")
    expect(Rafelo::Core::Session.count).to eq(0)
    expect(Rafelo::Core::AuditEvent.where(event: "sign_in", outcome: "success").count).to eq(0)
  end

  it "builds the sign-in form href through Urls" do
    get "/en/sign_in", params: { return_to: "/en/dummy/widgets" }

    expect(response).to have_http_status(:ok)
    expect(response).to have_resolvable_hrefs("sessions/new")
  end

  it "renders the sign-in page with the form" do
    expect { get "/en/sign_in" }.to within_budgets("sessions/new")

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('"component":"sessions/new"')
    expect(response).to match_page_schema("sessions/new")
    expect(response).to be_within_props_budget("sessions/new")
    expect(response).to have_resolvable_hrefs("sessions/new")
    expect(response).to match_policy_capabilities("sessions/new")
  end
end

RSpec.describe "Session refresh and expiry", type: :request do
  let(:viewer) { Struct.new(:id, :name).new(7, "Ada") }


  def session_with(expires_at: 5.minutes.from_now, grants_at: Time.current)
    session, token = Rafelo::Core::Session.start(
      viewer: viewer, access_token: "old-access", refresh_token: "old-refresh",
      access_expires_at: expires_at, grants: [ "billing:invoice:read" ]
    )
    session.update_column(:grants_refreshed_at, grants_at)
    [ session, "session_token=#{token}" ]
  end

  it "refreshes tokens and grants through the single-flight path" do
    stub_upstream(:post, "/auth/refresh", fixture: "auth/refresh.json", base_url: "http://localhost:4000")
    session, cookie = session_with(expires_at: 10.seconds.from_now, grants_at: 10.minutes.ago)
    kinds = []
    subscriber = ActiveSupport::Notifications.subscribe("upstream.call") { |*, payload| kinds << payload[:kind] }

    get "/en", headers: { "Cookie" => cookie }

    expect(response).to have_http_status(:ok)
    expect(kinds).to include(:refresh)
    session.reload
    expect(session.access_token).to eq("fresh-access")
    expect(session.permission_grants).to include("billing:invoice:create")
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber) if subscriber
  end

  it "re-fetches stale grants while the access token is still fresh" do
    stub_upstream(:post, "/auth/refresh", fixture: "auth/refresh.json", base_url: "http://localhost:4000")
    session, cookie = session_with(expires_at: 5.minutes.from_now, grants_at: 10.minutes.ago)

    get "/en", headers: { "Cookie" => cookie }

    expect(response).to have_http_status(:ok)
    expect(session.reload.permission_grants).to include("billing:invoice:create")
  end

  it "clears the cookie and redirects to sign-in for a dead session error" do
    session, cookie = session_with
    get "/en/dummy/expired", headers: { "Cookie" => cookie }

    expect(response).to have_http_status(:see_other)
    expect(response.location).to include("/en/sign_in")
    expect(response.location).to include("return_to=%2Fen%2Fdummy%2Fexpired")
    expect(Rafelo::Core::Session.exists?(session.id)).to be(false)
  end

  it "answers a dead session to a JSON caller with 401 and no redirect" do
    session, cookie = session_with
    get "/en/dummy/expired", headers: { "Cookie" => cookie, "Accept" => "application/json" }

    expect(response).to have_http_status(:unauthorized)
    expect(response.media_type).to eq("application/json")
    expect(response.location).to be_nil
    expect(JSON.parse(response.body).dig("error", "code")).to eq("auth.expired")
    expect(Rafelo::Core::Session.exists?(session.id)).to be(false)
  end

  it "clears the cookie and redirects to sign-in when refresh detects a dead session" do
    stub_upstream(:post, "/auth/refresh", fixture: "auth/expired.json", status: 401, base_url: "http://localhost:4000")
    session, cookie = session_with(expires_at: 10.seconds.from_now, grants_at: 10.minutes.ago)

    get "/en", headers: { "Cookie" => cookie }

    expect(response).to have_http_status(:see_other)
    expect(response.location).to include("/en/sign_in")
    expect(Rafelo::Core::Session.exists?(session.id)).to be(false)
    expect(Array(response.headers["Set-Cookie"]).join("\n")).to include("session_token=;")
    expect(Rafelo::Core::AuditEvent.where(event: "session_revoked", outcome: "failure").count).to eq(1)
  end

  it "forgets an idle session and clears its cookie" do
    session, cookie = session_with
    session.update_column(:last_seen_at, 31.minutes.ago)

    get "/en", headers: { "Cookie" => cookie }

    expect(response).to have_http_status(:found)
    expect(response.location).to include("/en/sign_in")
    expect(Rafelo::Core::Session.exists?(session.id)).to be(false)
    expect(Array(response.headers["Set-Cookie"]).join("\n")).to include("session_token=;")
  end

  it "keeps a dead session's target under the request locale" do
    session, cookie = session_with
    session.update_column(:last_seen_at, 31.minutes.ago)

    get "/th/dummy/widgets", headers: { "Cookie" => cookie }

    expect(response).to have_http_status(:found)
    expect(response.location).to end_with("/th/sign_in?return_to=%2Fth%2Fdummy%2Fwidgets")
  end

  it "answers a write without a session with 303 and the form target" do
    post "/th/dummy/widgets", headers: { "Referer" => "http://www.example.com/th/dummy/widgets/new" }

    expect(response).to have_http_status(:see_other)
    expect(response.location).to end_with("/th/sign_in?return_to=%2Fth%2Fdummy%2Fwidgets%2Fnew")
  end

  it "drops a foreign referer on a write without a session" do
    post "/th/dummy/widgets", headers: { "Referer" => "https://evil.example/th/dummy/widgets/new" }

    expect(response).to have_http_status(:see_other)
    expect(response.location).to end_with("/th/sign_in")
  end

  it "drops a cross-scheme referer on a write without a session" do
    https!
    post "/th/dummy/widgets", headers: { "Referer" => "http://www.example.com:443/th/dummy/widgets/new" }

    expect(response).to have_http_status(:see_other)
    expect(response.location).to end_with("/th/sign_in")
  end

  it "keeps a same-origin return_to for an IPv6 literal host" do
    post "/th/dummy/widgets",
         headers: { "Host" => "[::1]", "Referer" => "http://[::1]/th/dummy/widgets/new" }

    expect(response).to have_http_status(:see_other)
    expect(response.location).to end_with("/th/sign_in?return_to=%2Fth%2Fdummy%2Fwidgets%2Fnew")
  end

  it "keeps a same-origin return_to when the host case differs" do
    post "/th/dummy/widgets",
         headers: { "Host" => "EXAMPLE.com", "Referer" => "http://example.com/th/dummy/widgets/new" }

    expect(response).to have_http_status(:see_other)
    expect(response.location).to end_with("/th/sign_in?return_to=%2Fth%2Fdummy%2Fwidgets%2Fnew")
  end

  it "answers a write without a session to a JSON caller with 401", :csrf do
    post "/th/dummy/widgets",
         params: {}.to_json,
         headers: csrf_headers("Content-Type" => "application/json", "Accept" => "application/json")

    expect(response).to have_http_status(:unauthorized)
    expect(response.media_type).to eq("application/json")
    expect(JSON.parse(response.body).dig("error", "code")).to eq("auth.expired")
  end

  it "answers a JSON GET without a session with 401" do
    get "/en/dummy/widgets", headers: { "Accept" => "application/json" }

    expect(response).to have_http_status(:unauthorized)
    expect(response.media_type).to eq("application/json")
    expect(JSON.parse(response.body).dig("error", "code")).to eq("auth.expired")
  end

  it "answers a JSON write without a session when only the content type says JSON", :csrf do
    post "/th/dummy/widgets",
         params: {}.to_json,
         headers: csrf_headers("Content-Type" => "application/json", "Accept" => "*/*")

    expect(response).to have_http_status(:unauthorized)
    expect(response.media_type).to eq("application/json")
    expect(JSON.parse(response.body).dig("error", "code")).to eq("auth.expired")
  end

  it "keeps the redirect for an Inertia write with a JSON content type", :csrf do
    post "/th/dummy/widgets",
         params: {}.to_json,
         headers: csrf_headers(
           "Content-Type" => "application/json",
           "X-Inertia" => "true",
           "X-Inertia-Version" => Rafelo::Core::AssetVersion.call
         )

    expect(response).to have_http_status(:see_other)
    expect(response.location).to end_with("/th/sign_in")
  end

  it "answers a tokenless JSON write with the CSRF failure code", :csrf do
    post "/th/dummy/widgets",
         params: {}.to_json,
         headers: { "Content-Type" => "application/json", "Accept" => "application/json" }

    expect(response).to have_http_status(422)
    expect(JSON.parse(response.body).dig("error", "code")).to eq("request.csrf_failed")
  end

  it "answers a vendor JSON write without a session with 401", :csrf do
    post "/th/dummy/widgets",
         params: {}.to_json,
         headers: csrf_headers("Content-Type" => "application/vnd.api+json", "Accept" => "*/*")

    expect(response).to have_http_status(:unauthorized)
    expect(response.media_type).to eq("application/json")
    expect(JSON.parse(response.body).dig("error", "code")).to eq("auth.expired")
  end

  it "answers a vendor JSON GET without a session with 401" do
    get "/en/dummy/widgets", headers: { "Accept" => "application/vnd.api+json" }

    expect(response).to have_http_status(:unauthorized)
    expect(response.media_type).to eq("application/json")
    expect(JSON.parse(response.body).dig("error", "code")).to eq("auth.expired")
  end

  it "keeps the redirect for an Inertia GET with a vendor JSON accept" do
    get "/en/dummy/widgets",
        headers: {
          "Accept" => "application/vnd.api+json",
          "X-Inertia" => "true",
          "X-Inertia-Version" => Rafelo::Core::AssetVersion.call
        }

    expect(response).to have_http_status(:found)
    expect(response.location).to include("/en/sign_in")
  end

  describe "JSON media negotiation" do
    it "ignores a JSON type the client refused with q=0" do
      [ "text/html, application/vnd.api+json;q=0", "application/json;q=0" ].each do |accept|
        get "/en/dummy/widgets", headers: { "Accept" => accept }

        expect(response).to have_http_status(:found), "expected #{accept.inspect} to keep HTML"
      end

      get "/en/dummy/widgets", headers: { "Accept" => "text/html, application/vnd.api+json;q=0" }
      expect(response.location).to include("/en/sign_in")
    end

    it "keeps HTML when the client prefers it over vendor JSON" do
      get "/en/dummy/widgets", headers: { "Accept" => "text/html, application/vnd.api+json" }

      expect(response).to have_http_status(:found)
    end

    it "answers JSON when the client prefers vendor JSON by quality" do
      get "/en/dummy/widgets",
          headers: { "Accept" => "text/html;q=0.5, application/vnd.api+json;q=0.9" }

      expect(response).to have_http_status(:unauthorized)
      expect(response.media_type).to eq("application/json")
    end

    it "matches a vendor JSON subtype case-insensitively" do
      get "/en/dummy/widgets", headers: { "Accept" => "application/vnd.api+JSON" }

      expect(response).to have_http_status(:unauthorized)
      expect(response.media_type).to eq("application/json")
    end

    it "does not read a wildcard as a JSON preference" do
      [ "text/*", "application/*", "*/*" ].each do |accept|
        get "/en/dummy/widgets", headers: { "Accept" => accept }

        expect(response).to have_http_status(:found), "expected #{accept.inspect} to keep HTML"
      end
    end

    it "lets an explicit HTML format win over a JSON accept" do
      get "/en/dummy/widgets.html", headers: { "Accept" => "application/json" }
      expect(response).to have_http_status(:found)

      get "/en/dummy/widgets?format=html", headers: { "Accept" => "application/json" }
      expect(response).to have_http_status(:found)
    end

    it "keeps a JSON caller when the body carries a format field" do
      [ "xlsx", "html" ].each do |body_format|
        post "/th/dummy/widgets",
             params: { format: body_format, name: "fixture" }.to_json,
             headers: { "Content-Type" => "application/json", "Accept" => "application/json" }

        expect(response).to have_http_status(:unauthorized), "expected body format #{body_format.inspect} to stay JSON"
        expect(response.media_type).to eq("application/json")
      end
    end

    it "keeps a JSON caller when the query format is json" do
      post "/th/dummy/widgets?format=json",
           params: {}.to_json,
           headers: { "Content-Type" => "application/json", "Accept" => "text/html" }

      expect(response).to have_http_status(:unauthorized)
      expect(response.media_type).to eq("application/json")
    end

    it "treats a malformed Accept header as not JSON" do
      [ "garbage", "*/*, bogus", "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8,bogus" ].each do |accept|
        get "/en/dummy/widgets", headers: { "Accept" => accept }

        expect(response).to have_http_status(:found), "expected #{accept.inspect} to keep HTML"
      end
    end

    it "keeps a valid JSON preference beside a malformed Accept entry" do
      get "/en/dummy/widgets", headers: { "Accept" => "application/json, text/plain, bogus" }

      expect(response).to have_http_status(:unauthorized)
      expect(response.media_type).to eq("application/json")
    end

    it "reads the accept quality case-insensitively anywhere in the parameters" do
      [ "application/json;version=1;q=0", "application/json;Q=0" ].each do |accept|
        get "/en/dummy/widgets", headers: { "Accept" => accept }

        expect(response).to have_http_status(:found), "expected #{accept.inspect} to keep HTML"
      end

      get "/en/dummy/widgets",
          headers: { "Accept" => "text/html;q=0.5, application/json;version=1;Q=0.9" }

      expect(response).to have_http_status(:unauthorized)
      expect(response.media_type).to eq("application/json")
    end

    it "treats a malformed content type as not JSON" do
      [ "garbage", "application/json, text/html" ].each do |content_type|
        get "/en/dummy/widgets", headers: { "Content-Type" => content_type }

        expect(response).to have_http_status(:found), "expected #{content_type.inspect} to keep HTML"
      end
    end

    it "treats an invalid-byte media header as malformed instead of raising" do
      invalid = "\xE0\xA4".dup.force_encoding("UTF-8")

      get "/en/dummy/widgets", headers: { "Accept" => invalid }

      expect(response).to have_http_status(:found)

      get "/en/dummy/widgets", headers: { "Content-Type" => invalid }

      expect(response).to have_http_status(:found)
    end

    it "keeps JSON when the content type is JSON and the accept is a wildcard" do
      get "/en/dummy/widgets", headers: { "Content-Type" => "application/json", "Accept" => "*/*" }

      expect(response).to have_http_status(:unauthorized)
      expect(response.media_type).to eq("application/json")
    end
  end

  it "forgets an expired session and clears its cookie" do
    session, cookie = session_with
    session.update_column(:expires_at, 1.minute.ago)

    get "/en", headers: { "Cookie" => cookie }

    expect(Rafelo::Core::Session.exists?(session.id)).to be(false)
    expect(Array(response.headers["Set-Cookie"]).join("\n")).to include("session_token=;")
  end
end

RSpec.describe "Session lifecycle edges", type: :request do
  let(:viewer) { Struct.new(:id, :name).new(7, "Ada") }

  def session_with(last_seen_at: Time.current, expires_at: 5.minutes.from_now)
    session, token = Rafelo::Core::Session.start(
      viewer: viewer, access_token: "access", refresh_token: "refresh",
      access_expires_at: expires_at, grants: [ "billing:invoice:read" ]
    )
    session.update_column(:last_seen_at, last_seen_at)
    [ session, "session_token=#{token}" ]
  end

  before do
    stub_upstream(:post, "/auth/sign_in", fixture: "auth/sign_in.json", base_url: "http://localhost:4000")
  end

  it "keeps the other session on normal sign-out and revokes all on sign-out everywhere" do
    _, first = session_with
    _, second = session_with
    expect(Rafelo::Core::Session.count).to eq(2)

    delete "/en/sign_out", headers: { "Cookie" => first }
    expect(response).to have_http_status(:see_other)

    expect(Rafelo::Core::Session.count).to eq(1)
    expect(Array(response.headers["Set-Cookie"]).join("\n")).to include("session_token=;")

    delete "/en/sign_out_everywhere", headers: { "Cookie" => second }
    expect(response).to have_http_status(:see_other)
    expect(Rafelo::Core::Session.count).to eq(0)
    expect(Rafelo::Core::AuditEvent.where(event: "sign_out_everywhere", outcome: "success").count).to eq(1)
  end

  it "touches last_seen_at at most once per interval" do
    session, cookie = session_with(last_seen_at: 2.minutes.ago)
    seen = session.last_seen_at

    get "/en", headers: { "Cookie" => cookie }

    expect(session.reload.last_seen_at).to be_within(1.second).of(seen)
  end

  it "touches last_seen_at after the interval" do
    session, cookie = session_with(last_seen_at: 6.minutes.ago)

    get "/en", headers: { "Cookie" => cookie }

    expect(session.reload.last_seen_at).to be_within(5.seconds).of(Time.current)
  end

  it "keeps the session just inside the idle timeout and ends it just after" do
    live, live_cookie = session_with(last_seen_at: 29.minutes.ago)
    get "/en", headers: { "Cookie" => live_cookie }
    expect(Rafelo::Core::Session.exists?(live.id)).to be(true)

    idle, idle_cookie = session_with(last_seen_at: 30.minutes.ago - 1.second)
    get "/en", headers: { "Cookie" => idle_cookie }
    expect(Rafelo::Core::Session.exists?(idle.id)).to be(false)
    expect(Array(response.headers["Set-Cookie"]).join("\n")).to include("session_token=;")
  end

  it "keeps the old token when a refresh fails transiently" do
    stub_upstream(:post, "/auth/refresh", fixture: "auth/expired.json", status: 503, base_url: "http://localhost:4000")
    session, cookie = session_with(expires_at: 10.seconds.from_now)

    get "/en", headers: { "Cookie" => cookie }

    expect(response).to have_http_status(:ok)
    expect(Rafelo::Core::Session.exists?(session.id)).to be(true)
    expect(session.reload.access_token).to eq("access")
  end
end
