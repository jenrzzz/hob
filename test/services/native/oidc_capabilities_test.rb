require "test_helper"

# oidc.* (OIDC.md): an app is given sign-in through the household's provider,
# a person always confirming, and its secret reaches the app alone.
class OidcCapabilitiesTest < ActiveSupport::TestCase
  # Pocket ID v3, as far as clients go: PUT replaces the client, a field left
  # out reads as false or empty, a new client comes with a secret, and only a
  # new secret's answer holds it.
  class FakePocketId
    attr_reader :store, :calls

    def initialize
      @calls = []
      @groups = [ { "id" => "g-1", "name" => "hob-admins", "friendlyName" => "Admins", "userCount" => 1 },
                  { "id" => "g-2", "name" => "family", "friendlyName" => "Family", "userCount" => 3 } ]
      @store = {}
      @minted = 0
    end

    def add(id, **fields)
      @store[id] = { "id" => id, "name" => id, "callbackURLs" => [ "https://#{id}.example/cb" ], "isPublic" => false, "pkceEnabled" => true,
                     "isGroupRestricted" => false, "allowedUserGroups" => [], "credentials" => { "secrets" => [ { "id" => "old-1" } ] } }
                   .merge(fields.stringify_keys)
    end

    def call(method, path, body)
      @calls << [ method, path, body&.deep_dup ]
      parts = path.split("?").first.delete_prefix("/api/admin/").split("/")
      return page(@groups) if parts == %w[user-groups]
      return method == :post ? (@store[body["id"]] = blank.merge(body, "credentials" => { "secrets" => [ { "id" => "auto-1" } ] })) : page(@store.values) if parts == %w[clients]

      client = @store[parts[1]] or return nil
      case [ method, parts[2] ]
      in [ :get, nil ] then client.deep_dup
      in [ :put, nil ] then client.replace(blank.merge(body).merge(client.slice("id", "allowedUserGroups", "credentials")))
      in [ :put, "allowed-user-groups" ] then client.merge!("allowedUserGroups" => @groups.select { |g| body["userGroupIds"].include?(g["id"]) })
      in [ :get, "secrets" ] then secrets(client).deep_dup
      in [ :post, "secrets" ]
        made = { "id" => "new-#{@minted += 1}" }
        secrets(client) << made
        made.merge("secret" => "s3cret-#{@minted}")
      in [ :delete, "secrets" ] then secrets(client).reject! { |s| s["id"] == parts[3] } || {}
      end
    end

    def secret_ids(id) = secrets(@store[id]).map { |s| s["id"] }

    private

    def secrets(client) = client["credentials"]["secrets"]
    def page(rows) = { "data" => rows.deep_dup, "pagination" => { "totalPages" => 1 } }

    def blank
      { "callbackURLs" => [], "isPublic" => false, "pkceEnabled" => false, "skipConsent" => false, "isGroupRestricted" => false,
        "allowedUserGroups" => [], "credentials" => { "secrets" => [] } }
    end
  end

  class FakeCoolify
    attr_reader :env, :restarts
    attr_accessor :fail_with

    def initialize
      @env = {}
      @restarts = []
    end

    def call(method, path, body)
      return [ { "name" => "parlour", "uuid" => "app-1" }, { "name" => "twin", "uuid" => "a" }, { "name" => "twin", "uuid" => "b" } ] if path == "/applications"
      return @env.map { |key, value| { "key" => key, "value" => value } } if method == :get
      raise fail_with if fail_with

      path.end_with?("/restart") ? @restarts << path : @env[body[:key]] = body[:value]
      {}
    end
  end

  ASK = { "client" => "parlour", "app" => "parlour", "env_prefix" => "PARLOUR_OIDC",
          "callbacks" => [ "https://parlour.example/auth/callback" ], "groups" => [ "family" ] }.freeze
  SECRET = "PARLOUR_OIDC_CLIENT_SECRET".freeze

  setup do
    native_capabilities!
    @butler, = agent("butler", clearance: "personal")
    policy!(nil, "*", "allow")
    @pocket = FakePocketId.new
    @pocket.add("hobs-uuid", name: "hob")
    @coolify = FakeCoolify.new
    Sentinel::Native::OidcClientHandler.clients = OidcClients.new(
      provider: OidcClients::PocketId.new(transport: @pocket), coolify: Provision::Coolify.new(transport: @coolify),
      issuer: "https://id.example", own: "hobs-uuid"
    )
  end

  teardown { Sentinel::Native::OidcClientHandler.clients = nil }

  def submit(capability, arguments = {})
    as(@butler, realm: "personal") { Sentinel.submit!(agent: @butler, capability: capability, arguments: arguments, reason: "sign-in") }
  end

  def approved(capability, arguments)
    request = submit(capability, arguments)
    assert_equal "pending", request.status, "#{capability} waits for a person"
    Sentinel.decide!(request, decision: "allow", decider: @principal)
    request
  end

  def completed(capability, arguments)
    request = approved(capability, arguments)
    assert_equal "completed", request.status, request.error.to_s
    request.result
  end

  def refused(pattern, arguments, capability: "oidc.client.provision")
    writes = -> { @pocket.calls.count { |method, *| method != :get } }
    before = writes.call
    request = approved(capability, arguments)
    assert_equal "failed", request.status
    assert_match pattern, request.error
    assert_equal before, writes.call, "nothing was written at the provider"
    assert_empty @coolify.restarts
  end

  test "every write needs a person, even under an allow-everything rule; the lists do not" do
    caps = Capability.where("name LIKE 'oidc.%'").index_by(&:name)
    writes = %w[oidc.client.provision oidc.client.rotate oidc.group.change oidc.group.create]
    assert_equal (writes + %w[oidc.clients oidc.groups]).sort, caps.keys.sort
    assert_equal writes, caps.values.select(&:requires_person?).map(&:name).sort
    assert(caps.values.all? { |cap| cap.realm == "personal" && cap.input_schema["additionalProperties"] == false })

    submit("oidc.client.provision", ASK)
    assert_empty @pocket.calls, "nothing is asked of the provider before a person decides"
    assert_equal "completed", submit("oidc.clients").status
  end

  test "a person's own MCP endpoint, which asks nobody, offers only the lists; an agent's offers everything" do
    assert_equal %w[oidc_clients oidc_groups], (as(@principal, realm: "personal") { Mcp.tools.keys }).grep(/\Aoidc/)
    assert_raises(Mcp::UnknownTool) { as(@principal, realm: "personal") { Mcp.call("oidc_client_provision", ASK) } }
    assert_empty @pocket.calls
    assert_equal 6, Mcp::Agent.capabilities(@butler, "personal").keys.grep(/\Aoidc/).size
  end

  test "a new client is confidential, PKCE, limited to its groups, and its secret reaches only the app" do
    request = approved("oidc.client.provision", ASK)
    assert_equal "completed", request.status, request.error.to_s

    client = @pocket.store["parlour"]
    assert_equal [ false, true, true ], client.values_at("isPublic", "pkceEnabled", "isGroupRestricted")
    assert_equal [ "family" ], client["allowedUserGroups"].map { |g| g["name"] }
    assert_equal({ "PARLOUR_OIDC_ISSUER" => "https://id.example", "PARLOUR_OIDC_CLIENT_ID" => "parlour", SECRET => "s3cret-1" }, @coolify.env)
    assert_equal [ "/applications/app-1/restart" ], @coolify.restarts
    assert_equal [ true, true ], request.result.values_at("created", "new_secret")
    refute_match(/s3cret/, request.reload.attributes.to_json)
    assert_equal %w[new-1], @pocket.secret_ids("parlour"), "the one the provider made by itself is gone"
  end

  test "it is restricted from the moment it exists, before its groups are set" do
    completed("oidc.client.provision", ASK)
    writes = @pocket.calls.reject { |method, *| method == :get }
    assert_equal [ :post, "/api/admin/clients", true ], [ *writes[0].first(2), writes[0][2]["isGroupRestricted"] ]
    assert_match(/allowed-user-groups\z/, writes.find { |method, *| method == :put }[1])
  end

  test "what is asked for is checked before anything is written" do
    refused(/say who may sign in/, ASK.except("groups"))
    refused(/not both/, ASK.merge("everyone" => true))
    refused(/no group nobody.*family, hob-admins/, ASK.merge("groups" => [ "nobody" ]))
    refused(/callbacks is required/, ASK.except("callbacks"))
    [ "http://parlour.example/cb", "https://*.example/cb", "https://u@parlour.example/cb", "javascript:alert(1)", "https://" ].each do |bad|
      refused(/not an exact https URL/, ASK.merge("callbacks" => [ bad ]))
    end
    refused(/no Coolify app is named/, ASK.merge("app" => "app-1"))
    refused(/2 Coolify apps/, ASK.merge("app" => "twin"))
    refused(/client must be/, ASK.merge("client" => "../user-groups"))
    refused(/env_prefix must be/, ASK.merge("env_prefix" => "lower"))
    refused(/no client parlour to update/, ASK.merge("update" => true))
  end

  test "hob's own client and settings are out of reach, for both writes" do
    %w[hobs-uuid hob].each do |id|
      refused(/hob's own sign-in/, ASK.merge("client" => id, "update" => true))
      refused(/hob's own sign-in/, ASK.slice("app", "env_prefix").merge("client" => id), capability: "oidc.client.rotate")
    end
    refused(/may not start with HOB_/, ASK.merge("env_prefix" => "HOB_OIDC"))
  end

  test "a client that exists is changed only when the request says so, and keeps what was left out" do
    @pocket.add("parlour", skipConsent: true, disabled: true, notes: "ours", isGroupRestricted: true, allowedUserGroups: [ { "id" => "g-1", "name" => "hob-admins" } ])
    @coolify.env[SECRET] = "held"
    refused(/already exists.*update: true/, ASK)

    result = completed("oidc.client.provision", ASK.except("groups").merge("update" => true))
    client = @pocket.store["parlour"]
    assert_equal ASK["callbacks"], client["callbackURLs"]
    assert_equal [ true, true, true ], client.values_at("skipConsent", "isGroupRestricted", "pkceEnabled")
    assert_equal [ true, "ours" ], client.values_at("disabled", "notes"), "an update doesn't turn a client back on"
    assert_equal [ "hob-admins" ], result.dig("client", "who")
    assert_equal [ "held", false ], [ @coolify.env[SECRET], result["new_secret"] ], "the app keeps the secret it holds"
  end

  test "a failed hand-over leaves no live secret, and asking again finishes it" do
    @coolify.fail_with = Provision::Error.new("HTTP 500")
    request = approved("oidc.client.provision", ASK)
    assert_equal "failed", request.status
    assert_empty @pocket.secret_ids("parlour")

    @coolify.fail_with = nil
    result = completed("oidc.client.provision", ASK.merge("update" => true))
    assert_equal [ false, true ], result.values_at("created", "new_secret")
    assert_equal "s3cret-2", @coolify.env[SECRET]
  end

  test "rotate hands over a new secret, then deletes the older ones" do
    @pocket.add("parlour")
    ask = ASK.slice("client", "app", "env_prefix")
    refused(/nothing there to rotate/, ask, capability: "oidc.client.rotate")

    @coolify.env.merge!("PARLOUR_OIDC_CLIENT_ID" => "parlour", SECRET => "held")
    @coolify.fail_with = Provision::Error.new("HTTP 500")
    approved("oidc.client.rotate", ask)
    assert_equal %w[old-1], @pocket.secret_ids("parlour"), "the app still holds the old one, so it lives"

    @coolify.fail_with = nil
    assert_equal 1, completed("oidc.client.rotate", ask)["deleted_secrets"]
    assert_equal %w[new-2], @pocket.secret_ids("parlour")
    assert_equal "s3cret-2", @coolify.env[SECRET]
  end

  test "an app's variables that belong to another client are not mistaken for this one's" do
    @pocket.add("parlour")
    @coolify.env.merge!("PARLOUR_OIDC_CLIENT_ID" => "other", SECRET => "others")
    refused(/another client/, ASK.slice("client", "app", "env_prefix"), capability: "oidc.client.rotate")

    completed("oidc.client.provision", ASK.merge("update" => true))
    assert_equal [ "parlour", "s3cret-1" ], @coolify.env.values_at("PARLOUR_OIDC_CLIENT_ID", SECRET)
  end

  test "the list names clients and groups and marks hob's own" do
    result = submit("oidc.clients").result
    assert_equal [ [ "hobs-uuid", "everyone", 1, true ] ], result["clients"].map { |c| c.values_at("id", "who", "secrets", "hobs_own") }
    assert_equal %w[hob-admins family], result["groups"].map { |g| g["name"] }
  end

  test "the person deciding sees who, where, and which app" do
    card = Sentinel::DecisionContext.card(submit("oidc.client.provision", ASK.except("groups").merge("everyone" => true)))
    facts = card[:facts].to_h { |fact| fact.values_at(:label, :value) }
    assert_equal "parlour", facts["New client"]
    assert_match(/EVERYONE/, facts["Who may sign in"])
    assert_equal ASK["callbacks"].first, facts["Sends sign-ins to"]
    assert_match(/#{SECRET}/, facts["Sets on parlour"])
  end

  test "without a key it says so" do
    error = assert_raises(OidcClients::Error) { OidcClients::PocketId.new(url: "https://id.example", key: nil) }
    assert_match(/POCKET_ID_API_KEY is not set/, error.message)
  end
end
