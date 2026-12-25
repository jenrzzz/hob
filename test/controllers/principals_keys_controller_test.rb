require "test_helper"
require_relative "../support/fake_herald"

# Principals and every kind of key, from a person's phone: read with the
# app's key, changed only after a fresh passkey.
class PrincipalsKeysControllerTest < ActionDispatch::IntegrationTest
  setup do
    @muse, @agent_token = agent("muse")
    @mine = ApiKey.authenticate(@token)
  end

  teardown do
    Browse::Backends::Gofer.transport = nil
    Texts::Backends::Herald.transport = nil
    %w[HOB_TEST_GOFER_KEY GOFER_ADMIN_TOKEN HOB_TEST_HERALD_KEY HERALD_ADMIN_TOKEN].each { |name| ENV.delete(name) }
  end

  def elevate! = @mine.update!(elevated_until: 5.minutes.from_now)
  def send_json(path, params = {}) = post(path, params: params, headers: auth, as: :json)

  test "without a fresh passkey nothing is made, rotated, unfrozen or edited; revoking still works" do
    @muse.freeze_capabilities!(reason: "x")
    key = @muse.api_keys.sole
    [ [ "/v1/principals", { name: "new", kind: "human", max_clearance: "intimate" } ], [ "/v1/principals/#{@muse.id}/unfreeze" ],
      [ "/v1/principals/#{@muse.id}/delete" ],
      [ "/v1/principals/#{@principal.id}/keys", { surface: "x" } ], [ "/v1/keys/#{key.id}/rotate" ],
      [ "/v1/gofer_keys", { browser: "b" } ], [ "/v1/herald_keys", { backend: "h" } ] ].each do |path, params|
      send_json(path, params || {})
      assert_response :forbidden, path
      assert_equal "elevation_required", body["status"], path
    end
    assert @muse.reload.capabilities_frozen?
    assert_equal [ 1, 1 ], [ @principal.api_keys.count, @muse.api_keys.count ]

    send_json("/v1/keys/#{key.id}/revoke")
    assert_response :no_content
    assert_nil ApiKey.authenticate(@agent_token)
  end

  test "an agent reaches none of it, even with its key somehow raised" do
    ApiKey.authenticate(@agent_token).update!(elevated_until: 5.minutes.from_now)
    headers = { "Authorization" => "Bearer #{@agent_token}" }
    %w[/v1/principals /v1/gofer_keys /v1/gofer_keys/current /v1/herald_keys /v1/herald_keys/x].each do |path|
      get path, headers: headers
      assert_response :forbidden, path
    end
    post "/v1/principals/#{@principal.id}/keys", params: { surface: "x" }, headers: headers, as: :json
    assert_response :forbidden
    post "/v1/keys/#{@mine.id}/revoke", headers: headers, as: :json
    assert_response :forbidden
  end

  test "principals: listed with their keys, added, unfrozen; never a token or digest" do
    @muse.freeze_capabilities!(reason: "made up a quote")
    get "/v1/principals", headers: auth
    muse = body["principals"].find { |p| p["name"] == "muse" }
    assert_equal "made up a quote", muse["freeze_reason"]
    assert_equal [ true ], body["principals"].find { |p| p["name"] == @principal.name }["keys"].pluck("current")
    assert_no_match(/digest|hob_/, response.body)

    elevate!
    send_json("/v1/principals/#{@muse.id}/unfreeze")
    assert_not body.key?("frozen_at")
    send_json("/v1/principals", name: "marley", kind: "agent", max_clearance: "household")
    assert_response :created
    assert Principal.find_by(name: "marley").agent?
    send_json("/v1/principals", name: "marley", kind: "agent", max_clearance: "household")
    assert_response :unprocessable_entity
    assert_match(/taken/, body["error"])
    send_json("/v1/principals", name: "zed", kind: "agent", max_clearance: "nonsense")
    assert_response :unprocessable_entity
  end

  test "a principal never used is deleted; one with keys, a sign-in or a past is not" do
    elevate!
    send_json("/v1/principals/#{@muse.id}/delete")
    assert_response :unprocessable_entity
    assert_match(/still has keys/, body["error"])

    @muse.api_keys.destroy_all
    grant = @muse.sentinel_policies.create!(capability: "kat.search", effect: "allow")
    send_json("/v1/principals/#{@muse.id}/delete")
    assert_response :unprocessable_entity
    assert_match(/has been used \(sentinel policies\)/, body["error"])
    assert SentinelPolicy.exists?(grant.id), "a refused delete takes nothing with it"

    grant.destroy!
    send_json("/v1/principals/#{@muse.id}/delete")
    assert_response :no_content
    assert_not Principal.exists?(@muse.id)

    person = Principal.create!(name: "guest", kind: "human", max_clearance: "household", oidc_subject: "sub-guest")
    send_json("/v1/principals/#{person.id}/delete")
    assert_response :unprocessable_entity
  end

  test "every column that names a principal stops a delete" do
    actions = ActiveRecord::Base.connection.select_values(<<~SQL)
      SELECT confdeltype FROM pg_constraint WHERE contype = 'f' AND confrelid = 'principals'::regclass
    SQL
    assert_operator actions.size, :>, 50
    assert_equal [ "a" ], actions.uniq, "Principal#delete_unused! relies on no foreign key cascading or nullifying"
  end

  test "a key is minted and rotated, its token shown once and the new key not itself raised" do
    elevate!
    send_json("/v1/principals/#{@muse.id}/keys", surface: "phone", clearance: "household")
    assert_response :created
    assert_equal "no-store", response.headers["Cache-Control"]
    key = ApiKey.authenticate(body["token"])
    assert_equal [ @muse, "phone", "household", false ], [ key.principal, key.surface, key.default_clearance, key.elevated? ]

    send_json("/v1/keys/#{key.id}/rotate")
    assert_equal 1, body["rotated"]
    assert ApiKey.authenticate(body["token"])
    assert_not ApiKey.exists?(key.id)

    send_json("/v1/principals/#{@muse.id}/keys", surface: " ")
    assert_response :unprocessable_entity
    send_json("/v1/keys/#{@mine.id}/rotate")
    assert_response :unprocessable_entity
    assert ApiKey.exists?(@mine.id), "the app cannot cut itself off by rotating"
  end

  test "a gofer key's domains: read from its browser, replaced, and on the record" do
    browser("mini-chrome", kind: "gofer", config: { "url" => "http://mini.test:8378", "key_env" => "HOB_TEST_GOFER_KEY" })
    ENV["HOB_TEST_GOFER_KEY"] = "browsing-secret"
    ENV["GOFER_ADMIN_TOKEN"] = "admin-secret"
    sent = []
    Browse::Backends::Gofer.transport = lambda do |verb, _url, json, headers|
      sent << [ verb, json && JSON.parse(json), headers["X-Admin-Actor"] ]
      verb == "GET" ? [ 200, { "key" => { "name" => "hob", "domains" => [ "a.com" ] } }.to_json ] : [ 200, { "name" => "hob" }.merge(JSON.parse(json)).to_json ]
    end

    get "/v1/gofer_keys/current", params: { browser: "mini-chrome" }, headers: auth
    assert_equal({ "name" => "hob", "domains" => [ "a.com" ] }, body)
    elevate!
    send_json("/v1/gofer_keys", browser: "mini-chrome", key_name: "hob", domains: "")
    assert_response :unprocessable_entity
    assert_equal 1, sent.size, "a blank list is never sent without saying unrestricted"
    send_json("/v1/gofer_keys", browser: "mini-chrome", key_name: "hob", domains: "A.com\nb.com", rationale: "books")
    assert_response :ok
    assert_equal [ "PATCH", { "domains" => %w[a.com b.com] }, @principal.name ], sent.last
    get "/v1/gofer_keys", headers: auth
    assert_equal [ "mini-chrome" ], body["browsers"]
    assert_equal [ "a.com, b.com", "books", false ], [ *body["history"].sole.values_at("after", "rationale"), body["history"].sole.key?("before") ]
  end

  test "a herald key: listed, narrowed, and on the record" do
    text_backend("jenner-messages")
    ENV["HOB_TEST_HERALD_KEY"] = FakeHerald::KEY
    ENV["HERALD_ADMIN_TOKEN"] = FakeHerald::ADMIN_TOKEN
    Texts::Backends::Herald.transport = (herald = FakeHerald.new).to_proc
    herald.key("hob-family", scope: { "chats" => [ "any;+;chat100" ] })

    get "/v1/herald_keys/jenner-messages", headers: auth
    assert_equal [ [ "any;+;chat100" ], [], false ], body["keys"].sole.values_at("chats", "handles", "unscoped")
    elevate!
    change = { backend: "jenner-messages", key_name: "hob-family", permissions: %w[read], chats: "", handles: "" }
    send_json("/v1/herald_keys", change)
    assert_response :unprocessable_entity
    assert_equal 0, HeraldKeyChange.count
    send_json("/v1/herald_keys", change.merge(handles: "+15551234567"))
    assert_response :ok
    assert_equal({ "permissions" => %w[read], "scope" => { "handles" => [ "+15551234567" ] } }, herald.calls.last.json)
    get "/v1/herald_keys", headers: auth
    assert_equal "read, send; chats any;+;chat100", body["history"].sole["before"]
  end
end
