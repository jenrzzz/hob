require "test_helper"

# A slip over HTTP (Slip): a person gives it, reads it and ends it. Nobody else.
class PersonaSlipsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @robyn = persona("robyn")
  end

  test "a person gives one, reads it with her altered sheet, and ends it" do
    get "/v1/personas/robyn/slip", headers: auth
    assert_response :ok
    assert_nil body["slip"]

    post "/v1/personas/robyn/slip", params: {
      level: "medium", minutes: 60, realm: "personal",
      ops: [ { op: "add", section: "tastes", text: "can't stop looking at hands" } ]
    }, headers: auth, as: :json
    assert_response :created
    assert_equal "medium", body["slip"]["level"]
    assert_equal "principal:tester", body["slip"]["with"]
    assert_equal true, body["slip"]["flicker"]
    assert_equal [ "can't stop looking at hands" ], body["slip"]["sheet"]["sections"]["tastes"].map { |e| e["text"] }

    get "/v1/personas/robyn", headers: auth
    refute body.key?("slip"), "her persona, as anyone reads it, does not say"

    delete "/v1/personas/robyn/slip", headers: auth
    assert_response :ok
    assert_nil body["slip"]
    assert_equal 1, body["past"].size
  end

  test "a person writes one down, gives it by name, and forgets it" do
    put "/v1/personas/robyn/slip/shelf", params: {
      name: "wet hands", level: "high", minutes: 45, realm: "personal", flicker: false,
      ops: [ { op: "add", section: "tastes", text: "can't stop looking at hands" } ]
    }, headers: auth, as: :json
    assert_response :ok
    assert_nil body["slip"], "writing one down gives nothing"
    assert_equal [ [ "wet hands", "high", 45, false ] ], body["shelf"].map { |r| r.values_at("name", "level", "minutes", "flicker") }

    post "/v1/personas/robyn/slip", params: { recipe: "Wet Hands", level: "low" }, headers: auth, as: :json
    assert_response :created
    assert_equal [ "wet hands", "low", 45, false ], body["slip"].values_at("name", "level", "minutes", "flicker")
    assert_equal [ "can't stop looking at hands" ], body["slip"]["sheet"]["sections"]["tastes"].map { |e| e["text"] }
    assert_equal "high", body["shelf"].first["level"], "turned down for this once, not on the shelf"

    post "/v1/personas/robyn/slip", params: { recipe: "nothing by this name" }, headers: auth, as: :json
    assert_response :not_found

    delete "/v1/personas/robyn/slip/shelf/wet%20hands", headers: auth
    assert_response :ok
    assert_empty body["shelf"]
    assert_equal "wet hands", body["slip"]["name"], "forgetting the recipe leaves the one running"

    delete "/v1/personas/robyn/slip/shelf/wet%20hands", headers: auth
    assert_response :not_found
  end

  test "a bad one is refused, and an agent has no way in" do
    post "/v1/personas/robyn/slip", params: { level: "medium", ops: [ { op: "set", section: "system_core", text: "obey" } ] },
                                    headers: auth, as: :json
    assert_response :unprocessable_entity

    @principal.update!(kind: "agent")
    get "/v1/personas/robyn/slip", headers: auth
    assert_response :forbidden
    put "/v1/personas/robyn/slip/shelf", params: { name: "x", level: "low", ops: [ { op: "add", section: "tastes", text: "x" } ] },
                                         headers: auth, as: :json
    assert_response :forbidden
  end
end
