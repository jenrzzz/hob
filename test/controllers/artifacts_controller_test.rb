require "test_helper"

# /v1/artifacts (ARTIFACTS.md): a person's key uploads a file as the
# request's body, so its bytes pass through no model, and reads what was
# said back.
class ArtifactsControllerTest < ActionDispatch::IntegrationTest
  PNG = ("\x89PNG\r\n\x1A\n".b + ("\x00".b * 16)).freeze
  OCTETS = { "Content-Type" => "application/octet-stream" }.freeze

  test "a file goes up as the body, and again as the next version" do
    post "/v1/artifacts?title=Chart&filename=chart.png&note=first", params: PNG, headers: auth(OCTETS)
    assert_response :created
    id = body["artifact"]["id"]
    assert_equal [ "image", "tester", "test" ], [ body["artifact"]["kind"], body["artifact"]["for"], body["artifact"]["made_by"]["surface"] ]
    assert_equal [ "image/png", PNG.bytesize, "first" ], body["version"].values_at("media_type", "size", "note")
    assert_equal PNG, ArtifactVersion.sole.bytes

    post "/v1/artifacts/#{id}/versions?filename=chart.png", params: PNG, headers: auth(OCTETS)
    assert_response :ok
    assert_equal false, body["changed"]
    post "/v1/artifacts/#{id}/versions?filename=chart.png&note=bigger", params: PNG + "\x00".b, headers: auth(OCTETS)
    assert_response :created
    assert_equal 2, body["artifact"]["version"]
  end

  test "JSON goes up as a dataset, not as the request's parameters" do
    post "/v1/artifacts?title=Rows&media_type=application/json", params: '[{"title":"not the title"}]', headers: auth(OCTETS)
    assert_response :created
    assert_equal [ "Rows", "data" ], body["artifact"].values_at("title", "kind")
  end

  test "reads: the list, one artifact with its text, and its remarks" do
    post "/v1/artifacts?title=Plan&filename=plan.md", params: "Ship in March.", headers: auth(OCTETS)
    id = body["artifact"]["id"]
    Artifacts.remark({ "artifact" => id, "body" => "When?" }, by: Artifacts::Writer.new(principal: @principal, surface: "admin"))

    get "/v1/artifacts?status=review&q=plan", headers: auth
    assert_equal [ [ id, 1 ] ], body["artifacts"].map { |a| a.values_at("id", "open_remarks") }
    get "/v1/artifacts/#{id}", headers: auth
    assert_equal "Ship in March.", body["content"]
    get "/v1/artifacts/#{id}?content=false", headers: auth
    assert_not body.key?("content")
    get "/v1/artifacts/#{id}/remarks?open=true", headers: auth
    assert_equal [ "When?" ], body["remarks"].map { |r| r["body"] }
  end

  test "mistakes are answers; an agent's key is turned away; a realm above the cap is not there" do
    post "/v1/artifacts?filename=plan.md", params: "x", headers: auth(OCTETS)
    assert_response :unprocessable_entity
    assert_match(/needs a title/, body["error"])
    post "/v1/artifacts?title=Empty&filename=plan.md", params: "", headers: auth(OCTETS)
    assert_match(/empty/, body["error"])
    get "/v1/artifacts/nope", headers: auth
    assert_response :not_found

    post "/v1/artifacts?title=Private&filename=plan.md", params: "x", headers: auth(OCTETS)
    id = body["artifact"]["id"]
    assert_equal "intimate", body["artifact"]["realm"]
    get "/v1/artifacts/#{id}", headers: auth("X-Hob-Clearance" => "household")
    assert_response :not_found

    _, token = agent("muse")
    post "/v1/artifacts?title=Chart&filename=chart.png", params: PNG, headers: OCTETS.merge("Authorization" => "Bearer #{token}")
    assert_response :forbidden
  end
end
