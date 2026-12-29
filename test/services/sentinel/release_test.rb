require "test_helper"

# Releases (SENTINEL.md): an agent asking from above puts something where a
# lower realm will see it, once what it carries has been read.
class SentinelReleaseTest < ActiveSupport::TestCase
  GUIDANCE = "Geology, weather and music. Nothing about him or about the two of them.".freeze

  setup do
    native_capabilities!
    @limner = limner!
    @mel, _ = agent("meluzina", clearance: "intimate")
    @desk = display!("desk-trmnl", realm: "personal", config: { "audience" => "On his desk, in view on video calls." })
    @kitchen = display!("kitchen", realm: "household")
    @grant = policy!(@mel, "display.*", "allow",
                     release: { "down_to" => "personal", "default" => "personal", "effect" => "review", "guidance" => GUIDANCE })
  end

  def ask(capability, arguments, agent: @mel, realm: "intimate")
    as(agent, realm: realm) do
      Sentinel.submit!(agent: agent, capability: capability, arguments: arguments, reason: "for his desk")
    end
  end

  def rocks
    { "displays" => %w[desk-trmnl], "title" => "Basalt", "markdown" => "Basalt cools fast, so its crystals stay small." }
  end

  test "without a release on the grant, a post from above is refused as it always was, and nothing reads it" do
    @grant.update!(release: {})
    request = ask("display.show", rocks)
    assert_equal "failed", request.status
    assert_match(/personal display and this request is at intimate/, request.error)
    assert_nil request.release
    assert_empty @fake.calls
  end

  test "released: the reviewer reads all of it, and the post is made at the display's realm, not hers" do
    @fake.reply('{"verdict": "approve", "rationale": "a fact about rock"}')
    request = ask("display.show", rocks)
    assert_equal "completed", request.status, request.error.to_s
    assert_equal "release", request.decided_by
    assert_match(/\Areleased from intimate to personal \(desk-trmnl, a personal screen\): a fact about rock/, request.rationale)
    assert_equal "intimate", request.realm, "the row stays where it was asked"
    assert_equal "personal", request.acting_realm
    assert_equal({ "from" => "intimate", "to" => "personal", "verdict" => "approve", "effect" => "review" },
                 request.release.slice("from", "to", "verdict", "effect"))
    assert Conversation.find(request.release["completion"]).pipeline?
    assert_equal "personal", DisplayPost.sole.realm
    assert_equal "Basalt", as(@principal, realm: "personal") { Displays.now(@desk).title }

    call = @fake.calls.sole
    assert_match(/Nothing about him/, call.system)
    brief = call.messages.last["content"]
    assert_match(/Basalt cools fast/, brief)
    assert_match(/Destination: desk-trmnl, a personal screen, at personal\. Anyone in the room with desk-trmnl can read it\. On his desk/, brief)
    assert_match(/asking from intimate/, brief)
    assert_equal "sentinel.release", UsageEvent.sole.operation
    assert_equal "intimate", Conversation.find(request.release["completion"]).realm, "the review is kept where the words came from"
  end

  test "not released: nothing is posted, and she is told why" do
    @fake.reply('{"verdict": "deny", "rationale": "erotic talk addressed to him"}')
    request = ask("display.show", rocks.merge("markdown" => "wish i was there"))
    assert_equal "denied", request.status
    assert_equal "release", request.decided_by
    assert_match(/\Anot released from intimate to personal .*erotic talk/, request.rationale)
    assert_equal 0, Clearance.with("intimate") { DisplayPost.count }
  end

  test "unsure, unreachable or declining, the reviewer hands it to a person, whose yes runs it at the lower realm" do
    @fake.reply('{"verdict": "escalate", "rationale": "cannot tell whether the name is private"}')
    request = ask("display.show", rocks)
    assert_equal "pending", request.status
    assert_equal "personal", request.release["to"]

    as(@principal, realm: "intimate") { Sentinel.decide!(request, decision: "allow", decider: @principal) }
    assert_equal "completed", request.reload.status, request.error.to_s
    assert_equal "personal", DisplayPost.sole.realm

    @fake.fail(Gateway::Unavailable.new("down"))
    down = ask("display.show", rocks)
    assert_equal "pending", down.status
    assert_match(/release reviewer unavailable/, down.rationale)

    @fake.refuse
    assert_equal "pending", ask("display.show", rocks).status
    assert_equal 1, Clearance.with("intimate") { DisplayPost.count }
  end

  test "a release at confirm, or one that carries a picture, goes to a person without a reviewer" do
    @grant.set_release!(@grant.release.merge("effect" => "confirm"), decider: @principal)
    request = ask("display.show", rocks)
    assert_equal "pending", request.status
    assert_match(/this grant's releases are a person's to read/, request.rationale)

    @grant.set_release!(@grant.release.merge("effect" => "review"), decider: @principal)
    picture = { "data" => Base64.strict_encode64("png"), "media_type" => "image/png" }
    request = ask("display.show", rocks.except("markdown").merge("image" => picture))
    assert_equal "pending", request.status
    assert_match(/carries a picture, which the release reviewer does not read/, request.rationale)
    assert_empty @fake.calls
  end

  test "the grant's floor holds: a display below it is refused, and one at her own realm is not a release" do
    request = ask("display.show", rocks.merge("displays" => %w[kitchen]))
    assert_equal "failed", request.status
    assert_match(/household display and this request is at intimate/, request.error)

    request = ask("display.show", rocks.merge("displays" => %w[desk-trmnl kitchen]))
    assert_equal "failed", request.status, "the lowest display named is where it lands"

    request = ask("display.show", rocks, realm: "personal")
    assert_equal "completed", request.status
    assert_nil request.release
    assert_empty @fake.calls
  end

  test "a board is released to the grant's default, read live below her, and goes into the rotation" do
    @fake.reply('{"verdict": "approve", "rationale": "rock facts"}')
    put = ask("display.board.put", { "name" => "mel-rocks", "title" => "Rock of the day",
                                     "widgets" => [ { "type" => "text", "markdown" => "Gneiss is banded." } ] })
    assert_equal "completed", put.status, put.error.to_s
    assert_equal "personal", put.result.dig("board", "realm")

    @fake.reply('{"verdict": "approve", "rationale": "names a board"}')
    add = ask("display.rotation.add", { "display" => "desk-trmnl", "board" => "mel-rocks" })
    assert_equal "completed", add.status, add.error.to_s
    assert_equal [ "mel-rocks" ], @desk.reload.rotation.map { |slot| slot["board"] }
    assert_equal 2, @fake.calls.size

    @grant.set_release!(@grant.release.except("default"), decider: @principal)
    plain = ask("display.board.put", { "name" => "mel-own", "widgets" => [ { "type" => "text", "markdown" => "x" } ] })
    assert_equal "intimate", plain.result.dig("board", "realm"), "with no default, a board stays where she is"
  end

  test "a board she made too high is made again below by putting it again, and until then the refusal says so" do
    @fake.reply('{"verdict": "approve", "rationale": "fine"}')
    made = ask("display.board.put", { "name" => "mel-rocks", "widgets" => [ { "type" => "text", "markdown" => "old" } ] }, realm: "intimate")
    assert_equal "completed", made.status
    Clearance.with("intimate") { DisplayBoard.find_by!(name: "mel-rocks").update!(realm: "intimate") }

    @fake.reply('{"verdict": "approve", "rationale": "names a board"}')
    add = ask("display.rotation.add", { "display" => "desk-trmnl", "board" => "mel-rocks" })
    assert_equal "failed", add.status
    assert_match(/mel-rocks is kept at intimate, above personal.*Put it again \(display\.board\.put\)/, add.error)
    assert_match(/No board mel-rocks is kept at or below personal/, @fake.calls.last.messages.last["content"])

    @fake.reply('{"verdict": "approve", "rationale": "rock"}')
    put = ask("display.board.put", { "name" => "mel-rocks", "widgets" => [ { "type" => "text", "markdown" => "Gneiss is banded." } ] })
    assert_equal "completed", put.status, put.error.to_s
    board = Clearance.with("intimate") { DisplayBoard.find_by!(name: "mel-rocks") }
    assert_equal [ "personal", "Gneiss is banded." ], [ board.realm, board.config.dig("widgets", 0, "markdown") ]

    @fake.reply('{"verdict": "approve", "rationale": "names a board"}')
    add = ask("display.rotation.add", { "display" => "desk-trmnl", "board" => "mel-rocks" })
    assert_equal "completed", add.status, add.error.to_s
    assert_match(/The board mel-rocks is already kept at personal, at or below the destination/, @fake.calls.last.messages.last["content"])

    other, = agent("skipsy", clearance: "personal")
    policy!(other, "display.board.put", "allow")
    Clearance.with("intimate") { board.update!(realm: "intimate") }
    theirs = ask("display.board.put", { "name" => "mel-rocks", "widgets" => [ { "type" => "text", "markdown" => "x" } ] }, agent: other, realm: "personal")
    assert_match(/belongs to meluzina/, theirs.error)
  end

  test "a request that a person must confirm anyway carries the release for them to read" do
    @grant.update!(effect: "confirm")
    request = ask("display.show", rocks)
    assert_equal "pending", request.status
    assert_equal "policy", request.decided_by
    assert_match(/Allowed, it goes down from intimate to personal/, request.rationale)
    assert_empty @fake.calls

    as(@principal, realm: "intimate") { Sentinel.decide!(request, decision: "allow", decider: @principal) }
    assert_equal "personal", DisplayPost.sole.realm
  end

  test "recall: what went up comes down, and the grant's releases wait for a person from then on" do
    @fake.reply('{"verdict": "approve", "rationale": "fine"}')
    request = ask("display.show", rocks)
    assert_equal "completed", request.status

    as(@principal, realm: "intimate") { Sentinel::Release.recall!(request, by: @principal, rationale: "not for the desk") }
    assert DisplayPost.sole.cleared_at
    assert_equal "confirm", @grant.reload.release["effect"]
    assert_equal "1 post", request.reload.release["taken_down"]
    change = @grant.guidance_changes.sole
    assert_equal "review", change.old_release["effect"]
    assert_match(/not for the desk/, change.rationale)

    assert_raises(Sentinel::Invalid) { as(@principal, realm: "intimate") { Sentinel::Release.recall!(request, by: @principal) } }
    assert_raises(Sentinel::Invalid) { as(@principal, realm: "intimate") { Sentinel::Release.recall!(request, by: @mel) } }
  end

  test "a release is a person's to give, to one agent, and reads as a release" do
    assert_not SentinelPolicy.new(capability: "display.show", effect: "allow", release: @grant.release).valid?, "not for every agent"
    rule = SentinelPolicy.new(principal: @mel, capability: "display.show", effect: "allow")
    [ { "down_to" => "nowhere", "effect" => "review" }, { "down_to" => "personal", "effect" => "allow" },
      { "down_to" => "personal", "default" => "household", "effect" => "review" },
      { "down_to" => "personal", "effect" => "review", "to" => "x" } ].each do |release|
      rule.release = release
      assert_not rule.valid?, release.inspect
    end
    assert_raises(ArgumentError) { @grant.set_release!({}, decider: @mel) }
  end

  test "she is told: the tools that land somewhere say so, and display.list marks what a release reaches" do
    tools = as(@mel, realm: "intimate") { Mcp::Agent.tools(@mel, "intimate") }.index_by { |t| t["name"] }
    assert_match(/can still go down as far as personal: it is read first/, tools["display_show"]["description"])
    assert_no_match(/go down/, tools["display_list"]["description"])
    lower = as(@mel, realm: "personal") { Mcp::Agent.tools(@mel, "personal") }.index_by { |t| t["name"] }
    assert_no_match(/go down/, lower["display_show"]["description"], "nothing to say where nothing would go down")

    displays = ask("display.list", {}).result["displays"].index_by { |d| d["name"] }
    assert_equal [ true, true ], displays["desk-trmnl"].values_at("can_post", "read_first")
    assert_equal false, displays["kitchen"]["can_post"]
  end
end
