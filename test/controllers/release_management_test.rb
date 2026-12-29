require "test_helper"

# Releases (SENTINEL.md) as a person manages them: on a grant, on the
# request that went down, and on the display it went to. The admin pages
# and the API the companion app uses do the same things.
class ReleaseManagementTest < ActionDispatch::IntegrationTest
  RELEASE = { "down_to" => "personal", "default" => "personal", "effect" => "review", "guidance" => "Rocks only." }.freeze

  setup do
    admin_signing_in!
    native_capabilities!
    limner!
    @mel, = agent("meluzina", clearance: "intimate")
    @desk = display!("desk-trmnl", realm: "personal")
    @grant = policy!(@mel, "display.show", "allow")
  end

  teardown { admin_signed_out! }

  def released!
    @grant.set_release!(RELEASE, decider: @principal)
    @fake.reply('{"verdict": "approve", "rationale": "a rock"}')
    as(@mel, realm: "intimate") do
      Sentinel.submit!(agent: @mel, capability: "display.show", reason: "desk",
                       arguments: { "displays" => %w[desk-trmnl], "title" => "Basalt", "markdown" => "Fine-grained." })
    end
  end

  test "API: revise gives a grant a release, changes it and takes it away, each on the record" do
    post "/v1/sentinel/policies/#{@grant.id}/revise", params: { release: RELEASE, rationale: "her desk board" }, headers: auth, as: :json
    assert_response :ok
    assert_equal RELEASE, body["release"]
    assert_equal %w[household personal intimate], body["realms"]
    assert_equal %w[display.show], body["lands"]
    assert_equal({ "old" => {}, "new" => RELEASE }, body["history"].first["release"])
    assert_equal "her desk board", body["history"].first["rationale"]

    post "/v1/sentinel/policies/#{@grant.id}/revise", params: { release: RELEASE.merge("effect" => "allow") }, headers: auth, as: :json
    assert_response :unprocessable_entity
    assert_equal "review", @grant.reload.release["effect"]

    post "/v1/sentinel/policies/#{@grant.id}/revise", params: { guidance: "words" }, headers: auth, as: :json
    assert_equal RELEASE, body["release"], "left out, it stays"

    post "/v1/sentinel/policies/#{@grant.id}/revise", params: { release: {} }, headers: auth, as: :json
    assert_response :ok
    assert_nil body["release"]
    assert_equal [ "display.show" ], JSON.parse(get("/v1/sentinel/policies", headers: auth) && response.body).map { |r| r["capability"] }
  end

  test "API: a released request says so, is listed among releases, and can be recalled once" do
    request = released!
    assert_equal "completed", request.status, request.error.to_s

    get "/v1/sentinel/requests/#{request.id}", headers: auth
    assert_equal [ "intimate", "personal", "approve" ], body["release"].values_at("from", "to", "verdict")
    assert_equal true, body["can_recall"]
    assert_equal RELEASE, body.dig("grant", "release")

    get "/v1/sentinel/history", params: { kind: "releases" }, headers: auth
    assert_equal [ request.id ], body["items"].map { |row| row["id"] }
    assert_equal({ "from" => "intimate", "to" => "personal", "verdict" => "approve" }, body["items"].first["release"])

    post "/v1/sentinel/requests/#{request.id}/recall", params: { rationale: "not for the desk" }, headers: auth, as: :json
    assert_response :ok
    assert_equal false, body["can_recall"]
    assert_equal "1 post", body.dig("release", "taken_down")
    assert_equal "confirm", @grant.reload.release["effect"]

    post "/v1/sentinel/requests/#{request.id}/recall", headers: auth, as: :json
    assert_response :unprocessable_entity

    _, agent_token = agent("muse")
    post "/v1/sentinel/requests/#{request.id}/recall", headers: { "Authorization" => "Bearer #{agent_token}" }, as: :json
    assert_response :forbidden
  end

  test "API: a display's audience is a person's to say" do
    @grant.set_release!(RELEASE, decider: @principal)
    get "/v1/displays", headers: auth
    desk = body.sole
    assert_equal [ "desk-trmnl", "personal" ], desk.values_at("name", "realm")
    assert_equal [ { "grant" => @grant.id, "agent" => "meluzina", "capability" => "display.show" } ], desk["released_to_by"]

    patch "/v1/displays/#{@desk.id}", params: { audience: "On the desk, in view on calls." }, headers: auth, as: :json
    assert_equal "On the desk, in view on calls.", body["audience"]
    assert_match(/in view on calls/, Sentinel::Native::DisplayHandler.audience(@desk.reload))

    patch "/v1/displays/#{@desk.id}", params: { audience: "x" * 501 }, headers: auth, as: :json
    assert_response :unprocessable_entity
    patch "/v1/displays/#{@desk.id}", params: { audience: "" }, headers: auth, as: :json
    assert_nil body["audience"]
  end

  test "admin: the grant page sets and clears a release, and the list marks it" do
    admin_sign_in
    get "/admin/grants/#{@grant.id}"
    assert_select "select[name=?]", "release[down_to]"
    assert_select "p", /Applies to\s+display\.show/

    post "/admin/grants/#{@grant.id}", params: { guidance: "", release: RELEASE, rationale: "desk" }
    assert_redirected_to admin_grant_path(@grant)
    assert_equal RELEASE, @grant.reload.release
    assert_equal "allow", @grant.effect
    get "/admin/grants"
    assert_select "span.tag", /personal/

    post "/admin/grants/#{@grant.id}", params: { guidance: "", release: RELEASE.merge("down_to" => "") }
    assert_equal({}, @grant.reload.release)

    usage = policy!(@mel, "hob.usage", "allow")
    get "/admin/grants/#{usage.id}"
    assert_select "select[name=?]", "release[down_to]", count: 0
  end

  test "admin: a released request can be recalled from its page, and releases filter the history" do
    request = released!
    admin_sign_in
    get "/admin/sentinel/requests/#{request.id}"
    assert_select "form[action=?]", admin_recall_sentinel_request_path(request)

    get "/admin/sentinel", params: { kind: "releases" }
    assert_select "span.tag", /intimate → personal/

    post "/admin/sentinel/requests/#{request.id}/recall", params: { rationale: "no" }
    assert_redirected_to admin_sentinel_request_path(request)
    assert_equal "confirm", @grant.reload.release["effect"]
    get "/admin/sentinel/requests/#{request.id}"
    assert_select "form[action=?]", admin_recall_sentinel_request_path(request), count: 0
    assert_select "span.tag", "recalled"
  end

  test "admin: the displays page says who reaches each display and takes its audience" do
    @grant.set_release!(RELEASE, decider: @principal)
    admin_sign_in
    get "/admin/displays"
    assert_select "h2", "desk-trmnl"
    assert_select "a[href=?]", admin_grant_path(@grant)

    post "/admin/displays/#{@desk.id}", params: { audience: "On the desk." }
    assert_redirected_to admin_displays_path
    assert_equal "On the desk.", @desk.reload.config["audience"]
  end
end
