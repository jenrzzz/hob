require "test_helper"

# A fresh passkey raises the app's key for a few minutes, for what a stolen
# key must not do alone (AppSignInsController, V1::ElevationsController).
class ElevationTest < ActionDispatch::IntegrationTest
  setup do
    admin_signing_in!
    @verifier = SecureRandom.urlsafe_base64(48)
    challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(@verifier), padding: false)
    @params = { redirect_uri: "hob://signed-in", state: "st", code_challenge: challenge, code_challenge_method: "S256", device: "Phone", purpose: "elevate" }
    @key = ApiKey.authenticate(@token)
  end

  teardown { admin_signed_out! }

  def confirm!(**overrides)
    post "/app/sign_in", params: @params.merge(overrides)
    Rack::Utils.parse_query(URI(response.location).query)["code"]
  end

  def redeem(code, headers: auth)
    post "/v1/elevation", params: { code: code, code_verifier: @verifier }, headers: headers, as: :json
  end

  test "a passkey used now raises this key, for ten minutes, once" do
    get "/app/sign_in", params: @params
    assert_redirected_to "/login?fresh=1"
    get "/login?fresh=1"
    assert_select "input[name=fresh][value='1']"
    admin_sign_in(auth_time: Time.current.to_i)
    follow_redirect!
    assert_select "h1", /Allow sensitive changes/
    code = confirm!

    other = ApiKey.issue!(principal: @principal, surface: "other", default_clearance: "personal")
    redeem(code)
    assert_response :created
    assert @key.reload.elevated?
    assert_not ApiKey.authenticate(other).elevated?, "only the key that redeemed it"
    travel(ApiKey::ELEVATION + 1.second) { assert_not @key.reload.elevated? }

    redeem(code)
    assert_response :bad_request
    get "/app/sign_in", params: @params
    assert_redirected_to "/login?fresh=1", "one passkey, one code"
  end

  test "being signed in, or the provider's own older session, is not enough" do
    admin_sign_in(auth_time: 1.hour.ago.to_i)
    post "/app/sign_in", params: @params
    assert_redirected_to "/login?fresh=1"
    assert_equal 0, SignInGrant.count

    admin_sign_in(auth_time: 1.hour.ago.to_i)
    follow_redirect!
    assert_response :forbidden
    assert_match(/did not confirm a passkey/, response.body)

    get "/app/sign_in", params: @params
    admin_sign_in # a provider that does not say when
    follow_redirect!
    assert_response :forbidden
  end

  test "a passkey used too long before confirming has to be used again" do
    get "/app/sign_in", params: @params
    admin_sign_in(auth_time: Time.current.to_i)
    follow_redirect!
    travel AppSignInsController::FRESH + 5.seconds do
      post "/app/sign_in", params: @params
      assert_redirected_to "/login?fresh=1"
      admin_sign_in(auth_time: Time.current.to_i)
      assert_equal "elevate", Rack::Utils.parse_query(URI(response.location).query)["purpose"], "back to where it was"
    end
    assert_equal 0, SignInGrant.count
  end

  test "a sign-in code does not raise, and an elevate code does not sign in" do
    admin_sign_in(auth_time: Time.current.to_i)
    redeem(confirm!(purpose: nil))
    assert_response :bad_request
    assert_not @key.reload.elevated?

    post "/v1/app_sessions", params: { code: confirm!, code_verifier: @verifier }, as: :json
    assert_response :bad_request
    assert_equal 1, @principal.api_keys.count
  end

  test "another person's passkey, or an agent, raises nothing" do
    admin_sign_in(auth_time: Time.current.to_i)
    code = confirm!
    mallory = Principal.create!(name: "mallory", kind: @principal.kind, max_clearance: "intimate")
    token = ApiKey.issue!(principal: mallory, surface: "app:x", default_clearance: "intimate")
    redeem(code, headers: { "Authorization" => "Bearer #{token}" })
    assert_response :bad_request
    assert_not ApiKey.authenticate(token).elevated?

    _, agent_token = agent("muse")
    redeem("x", headers: { "Authorization" => "Bearer #{agent_token}" })
    assert_response :forbidden
  end
end
