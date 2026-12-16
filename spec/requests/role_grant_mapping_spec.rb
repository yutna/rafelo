require "rails_helper"

RSpec.describe "Upstream grants mapped through config/permission_mapping.yml", type: :request do
  if Dir.exist?(Rails.root.join("engines/example_orders"))
    let(:mapping) do
      Rafelo::Core::PermissionMapping.new(
        { "INVOICE_CLERK" => [ "example_orders:order:read" ] }
      )
    end

    before do
      allow(Rafelo::Core::PermissionMapping).to receive(:current).and_return(mapping)
    end

    it "signs in a role-granted viewer and lets them open the module page" do
      stub_request(:post, "http://localhost:4000/auth/sign_in")
        .to_return(
          status: 200,
          body: {
            viewer: { id: 7, name: "Ada" },
            access_token: "access-secret",
            refresh_token: "refresh-secret",
            expires_in: 300,
            grants: [ "INVOICE_CLERK" ]
          }.to_json,
          headers: { "Content-Type" => "application/json" }
        )
      stub_request(:get, "http://localhost:4000/orders")
        .with(query: hash_including({}))
        .to_return(
          status: 200,
          body: Rails.root.join("engines/example_orders/spec/fixtures/upstream/api/orders/index.json").read,
          headers: { "Content-Type" => "application/json" }
        )

      post "/en/sign_in", params: { email: "ada@example.test", password: "secret" }

      expect(response).to have_http_status(:see_other)
      expect(Rafelo::Core::Session.first.permission_grants).to eq([ "example_orders:order:read" ])
      cookie = Array(response.headers["Set-Cookie"]).join("\n").split(";").first

      get "/en/example_orders/orders", headers: { "Cookie" => cookie }

      expect(response).to have_http_status(:ok)
    end
  end
end
