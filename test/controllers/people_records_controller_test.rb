require "test_helper"

# People and records on a person's phone: reading both, and restoring and
# purging what was retracted, a purge only after a fresh passkey.
class PeopleRecordsControllerTest < ActionDispatch::IntegrationTest
  setup do
    native_capabilities!
    @muse, @agent_token = agent("muse")
    @orders = Records.create_collection(
      { "name" => "orders", "key" => "order_id", "description" => "Orders", "realm" => "household",
        "schema" => { "type" => "object", "required" => %w[order_id] } }, owner: @principal
    )
    @writer = Records::Writer.new(principal: @muse, surface: "gofer")
    Records.put({ "collection" => "orders", "data" => { "order_id" => "113-1", "total" => 64.18 } }, by: @writer)
  end

  def elevate! = ApiKey.authenticate(@token).update!(elevated_until: 5.minutes.from_now)
  def retract! = Records.delete({ "collection" => "orders", "key" => "113-1", "reason" => "a test order" }, by: @writer)

  test "people: everyone, a search, the loops, and one person's brief" do
    by = People::Writer.new(principal: @muse, surface: "muse")
    eugene = Current.set(clearance: "household") do
      People.create({ "display_name" => "Ada (new)", "handles" => [ "+15559990000" ] }, by: by)
      People.create({ "display_name" => "Eugene", "handles" => [ "+15550001111" ] }, by: by).tap do |p|
        People.record({ "person" => p.id, "kind" => "reached_out", "direction" => "inbound", "channel" => "text", "at" => 2.days.ago.iso8601, "summary" => "text" }, by: by)
        People.note({ "person" => p.id, "body" => "Festival crew" }, by: by)
      end
    end
    get "/v1/people", headers: auth
    assert_equal [ "Ada (new)", "Eugene" ], body["people"].pluck("display_name")
    get "/v1/people", params: { q: "euge" }, headers: auth
    assert_equal [ 1, eugene.id ], [ body["people"].last["open_loops"], body["people"].sole["id"] ]
    get "/v1/people/loops", headers: auth
    assert_equal "Eugene", body["loops"].sole.dig("person", "display_name")
    get "/v1/people/#{eugene.id}", headers: auth
    assert_equal "+15550001111", body.dig("person", "handles", 0, "address")
    assert_equal "Festival crew", body.dig("notes", 0, "body")
    get "/v1/people/nobody", headers: auth
    assert_response :not_found
  end

  test "a person's contacts are imported from their phone, and stay out of the logs" do
    post "/v1/people/import", params: { realm: "household", cards: [ { name: "Eugene Fox", handles: [ { address: "5550001111", label: "mobile" } ] } ] },
                              headers: auth, as: :json
    assert_response :ok
    assert_equal "created", body["results"].sole["outcome"]
    get "/v1/people", headers: auth
    assert_equal [ [ "Eugene Fox" ], "household" ], [ body["people"].pluck("display_name"), body["realms"].first ]
    post "/v1/people/import", params: { cards: [] }, headers: auth, as: :json
    assert_response :unprocessable_entity
    post "/v1/people/import", params: { cards: [ { name: "X", handles: [] } ] }, headers: { "Authorization" => "Bearer #{@agent_token}" }, as: :json
    assert_response :forbidden

    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal({ "cards" => "[FILTERED]" }, filter.filter("cards" => [ { "name" => "Eugene" } ]))
  end

  test "records: collections, one collection, and a retracted record restored" do
    get "/v1/records", headers: auth
    assert_equal [ "orders", 1, true ], body["collections"].sole.values_at("name", "count", "has_schema")

    retract!
    get "/v1/records/orders", headers: auth
    assert_empty body["records"]
    gone = body["retracted"].sole
    assert_equal [ "rec:orders:113-1", "a test order", "muse" ], gone.values_at("ref", "reason", "by")

    post "/v1/records/r/#{gone['id']}/restore", params: { reason: "kept" }, headers: auth, as: :json
    assert_response :ok
    assert_equal 64.18, body.dig("data", "total")
    assert_equal @principal, Record.sole.versions.first.principal
    post "/v1/records/r/#{gone['id']}/restore", headers: auth, as: :json
    assert_response :unprocessable_entity
  end

  test "a purge needs a fresh passkey, and something retracted" do
    record = Record.sole
    retract!
    post "/v1/records/r/#{record.id}/purge", headers: auth, as: :json
    assert_response :forbidden
    assert_equal "elevation_required", body["status"]
    assert Record.exists?(record.id)

    elevate!
    post "/v1/records/r/#{record.id}/purge", headers: auth, as: :json
    assert_response :no_content
    assert_equal [ 0, 0 ], [ Record.count, RecordVersion.count ]

    Records.put({ "collection" => "orders", "data" => { "order_id" => "2" } }, by: @writer)
    post "/v1/records/r/#{Record.sole.id}/purge", headers: auth, as: :json
    assert_response :unprocessable_entity
  end

  test "a collection is restored, or purged once its name is typed" do
    Records.delete_collection({ "collection" => "orders", "reason" => "x" }, by: @writer)
    post "/v1/records/orders/restore", headers: auth, as: :json
    assert_response :ok
    assert_not body.key?("retracted_at")

    Records.delete_collection({ "collection" => "orders", "reason" => "x" }, by: @writer)
    post "/v1/records/orders/purge", params: { confirm_name: "orders" }, headers: auth, as: :json
    assert_response :forbidden
    elevate!
    post "/v1/records/orders/purge", params: { confirm_name: "nope" }, headers: auth, as: :json
    assert_response :unprocessable_entity
    post "/v1/records/orders/purge", params: { confirm_name: "orders" }, headers: auth, as: :json
    assert_response :no_content
    assert_equal 0, RecordCollection.count
  end

  test "an agent reaches neither here" do
    %w[/v1/people /v1/people/loops /v1/records /v1/records/orders].each do |path|
      get path, headers: { "Authorization" => "Bearer #{@agent_token}" }
      assert_response :forbidden, path
    end
  end
end
