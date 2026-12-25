require "test_helper"

# The rules over HTTP (SENTINEL.md, "Policies"): people only. Updating
# guidance writes through the same audited path (GuidanceChange) as a
# petition's approval and the admin UI, no matter which door it came
# through, and so do constraints; effect and limits stay unaudited config.
class PoliciesControllerTest < ActionDispatch::IntegrationTest
  setup { @muse, = agent("muse") }

  test "an agent cannot manage policies" do
    _, token = agent("muse2")
    post "/v1/sentinel/policies", params: { capability: "hob.usage", effect: "allow" },
         headers: { "Authorization" => "Bearer #{token}" }, as: :json
    assert_response :forbidden
  end

  test "updating guidance logs who, when, old and new text, and leaves the effect alone" do
    rule = policy!(@muse, "browse.open", "review", guidance: "Amazon order and product pages for YNAB bookkeeping.")

    patch "/v1/sentinel/policies/#{rule.id}",
          params: { guidance: "Amazon pages, and read-only parcel tracking on ups.com, fedex.com, usps.com.",
                    rationale: "widened per the approved petition" },
          headers: auth, as: :json
    assert_response :ok
    assert_equal "review", body["effect"]
    assert_equal "Amazon pages, and read-only parcel tracking on ups.com, fedex.com, usps.com.", body["guidance"]

    rule.reload
    assert_equal "review", rule.effect
    change = rule.guidance_changes.sole
    assert_equal "admin", change.source
    assert_equal "human", change.decided_by
    assert_equal @principal, change.decider
    assert_equal "Amazon order and product pages for YNAB bookkeeping.", change.old_guidance
    assert_equal "widened per the approved petition", change.rationale
  end

  test "updating effect alongside guidance changes both, but only guidance is audited" do
    rule = policy!(@muse, "hob.usage", "review", guidance: "old")
    patch "/v1/sentinel/policies/#{rule.id}", params: { effect: "allow", guidance: "new" }, headers: auth, as: :json
    assert_response :ok
    rule.reload
    assert_equal "allow", rule.effect
    assert_equal "new", rule.guidance
    assert_equal 1, rule.guidance_changes.count
  end

  test "updating constraints is audited like guidance" do
    rule = policy!(@muse, "records.get", "allow", constraints: { "collection" => { "pattern" => "^amazon" } })
    patch "/v1/sentinel/policies/#{rule.id}", params: { constraints: { collection: { pattern: "^(amazon|fsa-claims$)" } } },
          headers: auth, as: :json
    assert_response :ok
    assert_equal "^(amazon|fsa-claims$)", body.dig("constraints", "collection", "pattern")
    change = rule.guidance_changes.sole
    assert_equal({ "collection" => { "pattern" => "^amazon" } }, change.old_constraints)
    assert_equal @principal, change.decider
  end

  test "updating effect without guidance is not audited" do
    rule = policy!(@muse, "hob.usage", "review", guidance: "old")
    patch "/v1/sentinel/policies/#{rule.id}", params: { effect: "allow" }, headers: auth, as: :json
    assert_response :ok
    assert_equal "allow", rule.reload.effect
    assert_equal 0, rule.guidance_changes.count
  end

  test "one rule comes with its history, newest first, each change only what moved" do
    rule = policy!(@muse, "hob.usage", "review", guidance: "old", constraints: { "since" => { "max" => 10 } })
    post "/v1/sentinel/policies/#{rule.id}/revise", params: { guidance: "new", effect: "confirm", rationale: "clearer" }, headers: auth, as: :json
    assert_equal "confirm", rule.reload.effect
    post "/v1/sentinel/policies/#{rule.id}/revise", params: { constraints: {} }, headers: auth, as: :json
    assert_empty body["constraints"], "an empty object takes the constraints away"

    get "/v1/sentinel/policies/#{rule.id}", headers: auth
    assert_response :ok
    latest, first = body["history"]
    assert_equal({ "old" => { "since" => { "max" => 10 } }, "new" => {} }, latest["constraints"])
    assert_empty latest.keys & %w[guidance effect]
    assert_equal({ "old" => "review", "new" => "confirm" }, first["effect"])
    assert_equal({ "old" => "old", "new" => "new" }, first["guidance"])
    assert_equal [ "clearer", @principal.name ], first.values_at("rationale", "by")

    _, token = agent("muse3")
    get "/v1/sentinel/policies/#{rule.id}", headers: { "Authorization" => "Bearer #{token}" }
    assert_response :forbidden
    post "/v1/sentinel/policies/#{rule.id}/revise", params: { effect: "allow" }, headers: { "Authorization" => "Bearer #{token}" }, as: :json
    assert_response :forbidden
    post "/v1/sentinel/policies/#{rule.id}/revise", params: { constraints: { since: { pattern: "(" } } }, headers: auth, as: :json
    assert_response :unprocessable_entity
  end

  test "writing back the same guidance over the API is a no-op" do
    rule = policy!(@muse, "hob.usage", "review", guidance: "same")
    assert_no_difference -> { GuidanceChange.count } do
      patch "/v1/sentinel/policies/#{rule.id}", params: { guidance: "same" }, headers: auth, as: :json
    end
  end
end
