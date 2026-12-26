require "test_helper"

# oidc.group.* (OIDC.md): who the household's sign-in groups hold, a person
# always confirming, and never one that lets people into hob itself.
class OidcGroupCapabilitiesTest < ActiveSupport::TestCase
  # Pocket ID v2, as far as groups go. PUT users replaces the whole set.
  class FakePocketId
    attr_reader :members, :writes
    attr_accessor :own

    def initialize
      @writes = []
      @users = %w[jenner tessa rowan].map { |name| { "id" => "u-#{name}", "username" => name, "displayName" => name.capitalize, "disabled" => false } }
      @users << { "id" => OidcGroups::API_USER, "username" => "static-api-user", "displayName" => "Static API User" }
      @groups = [ { "id" => "g-1", "name" => "hob-admins", "friendlyName" => "Admins" }, { "id" => "g-2", "name" => "family", "friendlyName" => "Family" } ]
      @members = { "g-1" => %w[u-jenner], "g-2" => %w[u-jenner u-rowan] }
      @own = { "id" => "hobs-uuid", "name" => "hob", "isGroupRestricted" => true, "allowedUserGroups" => [ { "id" => "g-1" } ] }
    end

    def call(method, path, body)
      @writes << path unless method == :get
      case [ method, *path.split("?").first.delete_prefix("/api/").split("/") ]
      in [ :get, "users" ] then page(@users)
      in [ :get, "user-groups" ] then page(@groups)
      in [ :get, "oidc", "clients" ] then page([ @own, { "id" => "mise", "name" => "mise", "isGroupRestricted" => true, "allowedUserGroups" => [ { "id" => "g-2" } ] } ].compact)
      in [ :get, "oidc", "clients", _ ] then @own
      in [ :post, "user-groups" ]
        @members["g-3"] = []
        (@groups << body.merge("id" => "g-3")).last
      in [ :get, "user-groups", id ] then @groups.find { |g| g["id"] == id }&.merge("users" => @users.select { |u| @members[id].include?(u["id"]) })
      in [ :put, "user-groups", id, "users" ]
        @members[id] = body["userIds"]
        {}
      end
    end

    private

    def page(rows) = { "data" => rows.deep_dup, "pagination" => { "totalPages" => 1 } }
  end

  setup do
    native_capabilities!
    @butler, = agent("butler", clearance: "personal")
    policy!(nil, "*", "allow")
    @pocket = FakePocketId.new
    Sentinel::Native::OidcGroupHandler.groups = OidcGroups.new(provider: OidcClients::PocketId.new(transport: @pocket), own: "hobs-uuid")
  end

  teardown { Sentinel::Native::OidcGroupHandler.groups = nil }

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

  def refused(pattern, capability, arguments)
    request = approved(capability, arguments)
    assert_equal "failed", request.status
    assert_match pattern, request.error
    assert_empty @pocket.writes
  end

  test "the list says who is in each group and what that opens, and leaves out hob's own API account" do
    result = submit("oidc.groups").result
    assert_equal [ [ "family", %w[jenner rowan], %w[mise], false ], [ "hob-admins", %w[jenner], %w[hob], true ] ],
                 result["groups"].map { |g| g.values_at("name", "members", "lets_into", "hobs_own") }
    assert_equal %w[jenner rowan tessa], result["people"].map { |person| person["username"] }
  end

  test "a group is made with its people" do
    group = completed("oidc.group.create", "group" => "movie-night", "members" => %w[jenner tessa])["group"]
    assert_equal [ "movie-night", "Movie night", %w[jenner tessa], [] ], group.values_at("name", "label", "members", "lets_into")
  end

  test "a group is not made twice, badly named, or with somebody who has no account" do
    refused(/already exists/, "oidc.group.create", "group" => "family")
    refused(/group must be/, "oidc.group.create", "group" => "Movie Night")
    refused(/no account stranger/, "oidc.group.create", "group" => "movie-night", "members" => %w[stranger])
    refused(/no account static-api-user/, "oidc.group.create", "group" => "movie-night", "members" => %w[static-api-user])
  end

  test "a change adds and takes out by name and leaves everybody else, as the group is when it runs" do
    request = submit("oidc.group.change", { "group" => "family", "add" => %w[tessa], "remove" => %w[rowan] })
    @pocket.members["g-2"] = %w[u-rowan]
    Sentinel.decide!(request, decision: "allow", decider: @principal)
    assert_equal [ "completed", %w[u-tessa] ], [ request.status, @pocket.members["g-2"] ]
    assert_equal [ 1, 1 ], request.result.values_at("added", "removed")
  end

  test "a change that changes nothing writes nothing, and one that says nothing or both is refused" do
    assert_equal [ 0, 0 ], completed("oidc.group.change", "group" => "family", "add" => %w[rowan]).values_at("added", "removed")
    refused(/say who/, "oidc.group.change", "group" => "family")
    refused(/both added and removed/, "oidc.group.change", "group" => "family", "add" => %w[tessa], "remove" => %w[tessa])
    refused(/there is no group nope/, "oidc.group.change", "group" => "nope", "add" => %w[tessa])
  end

  test "a group that lets people into hob is out of reach, and if hob can't tell, every group is" do
    refused(/lets people into hob itself/, "oidc.group.change", "group" => "hob-admins", "add" => %w[tessa])
    @pocket.own["allowedUserGroups"] << { "id" => "g-2" }
    refused(/lets people into hob itself/, "oidc.group.change", "group" => "family", "remove" => %w[rowan])
    @pocket.own = nil
    refused(/can't tell/, "oidc.group.change", "group" => "family", "add" => %w[tessa])
  end

  test "the person deciding sees the group and who" do
    facts = ->(request) { Sentinel::DecisionContext.card(request)[:facts].to_h { |fact| fact.values_at(:label, :value) } }
    assert_equal [ "movie-night", "nobody yet" ], facts[submit("oidc.group.create", { "group" => "movie-night" })].values_at("New group", "With")
    change = facts[submit("oidc.group.change", { "group" => "family", "add" => %w[tessa] })]
    assert_equal [ "family", "tessa", nil ], change.values_at("Group", "Adds", "Takes out")
  end
end
