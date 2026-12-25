require "test_helper"

# /v1/locations (LOCATIONS.md): a person's trail, from their phone, for them.
class LocationsControllerTest < ActionDispatch::IntegrationTest
  setup { travel_to Time.utc(2026, 12, 25, 20) }

  def key(principal = @principal, surface: "app:Test iPhone", elevated: false)
    token = ApiKey.issue!(principal: principal, surface: surface, default_clearance: "intimate")
    ApiKey.authenticate(token).update!(elevated_until: 5.minutes.from_now) if elevated
    { "Authorization" => "Bearer #{token}" }
  end

  def fix(at, **rest)
    { at: at, latitude: 37.774929, longitude: -122.419416, accuracy: 4.8 }.merge(rest)
  end

  def record(*fixes, person: @principal.name, headers: @phone ||= key)
    post "/v1/locations", params: { person: person, fixes: fixes }, headers: headers, as: :json
  end

  test "a phone's fixes are kept as precisely as they came, and sent again are nothing" do
    fixes = [ fix("2026-12-25T18:00:00.250Z", altitude: -3.5, speed: 1.4, course: 271.0), fix("2026-12-25T18:00:10Z") ]
    record(*fixes)
    assert_response :ok
    assert_equal({ "recorded" => 2, "refused" => [] }, body)
    record(*fixes)
    assert_equal 0, body["recorded"]

    get "/v1/locations", params: { from: "2026-12-25T18:00:00Z", to: "2026-12-25T18:00:10Z" }, headers: @phone
    assert_equal({ "at" => "2026-12-25T18:00:00.250Z", "latitude" => 37.774929, "longitude" => -122.419416, "accuracy" => 4.8,
                   "altitude" => -3.5, "speed" => 1.4, "course" => 271.0, "surface" => "app:Test iPhone" }, body["fixes"].sole)
    assert_equal [ @principal.name, 2 ], [ body["person"], body.dig("kept", "count") ]
    assert_equal [ "intimate" ], LocationFix.distinct.pluck(:realm), "as high as the phone's key goes"
  end

  test "one bad fix is refused with why, and the rest are kept" do
    record(fix("2026-12-25T18:00:00Z"), fix("2026-12-25T18:01:00Z", latitude: 91), fix("2026-12-26T18:00:00Z"),
           fix("yesterday"), fix("2026-12-25T18:02:00Z", place: "home"), fix("2026-12-25T18:03:00Z", accuracy: nil), "here")
    assert_response :ok
    assert_equal [ 1, [ 1, 2, 3, 4, 5, 6 ] ], [ body["recorded"], body["refused"].pluck("index") ]
    record
    assert_response :unprocessable_entity
  end

  test "another person in the house, cleared as high, neither reads, deletes, nor is given them" do
    record(fix("2026-12-25T18:00:00Z"))
    tessa = Principal.create!(name: "tessa", kind: "human", max_clearance: "intimate")
    hers = key(tessa, elevated: true)
    get "/v1/locations", headers: hers
    assert_equal [ [], 0 ], [ body["fixes"], body.dig("kept", "count") ]
    delete "/v1/locations", headers: hers
    assert_equal 0, body["deleted"]
    record(fix("2026-12-25T18:00:00Z"), headers: hers)
    assert_response :unprocessable_entity
    assert_equal 1, LocationFix.count
  end

  test "an agent has no way in, and no capability names it" do
    _agent, token = agent
    headers = { "Authorization" => "Bearer #{token}" }
    get "/v1/locations", headers: headers
    assert_response :forbidden
    record(fix("2026-12-25T18:00:00Z"), headers: headers)
    assert_response :forbidden
    delete "/v1/locations", headers: headers
    assert_response :forbidden
    native_capabilities!
    assert_empty Capability.where("name LIKE 'location%'")
  end

  test "deleting takes a fresh passkey, and only the times given" do
    record(fix("2026-12-24T18:00:00Z"), fix("2026-12-25T18:00:00Z"))
    delete "/v1/locations", headers: @phone
    assert_response :forbidden
    assert_equal "elevation_required", body["status"]

    fresh = key(elevated: true)
    delete "/v1/locations?from=2026-12-25T00:00:00Z&to=2026-12-26T00:00:00Z", headers: fresh
    assert_equal 1, body["deleted"]
    delete "/v1/locations?from=soon", headers: fresh
    assert_response :unprocessable_entity
    assert_equal 1, LocationFix.count
    delete "/v1/locations", headers: fresh
    assert_equal 0, LocationFix.count
  end

  test "fixes stay out of the logs" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal({ "fixes" => "[FILTERED]" }, filter.filter("fixes" => [ { "latitude" => 37.7 } ]))
  end
end
