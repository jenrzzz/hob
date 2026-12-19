require "test_helper"

# display.* (DISPLAY.md, "Agents"): an agent lists the displays, puts
# something on a screen or in a reader, previews it, and takes it down.
class DisplayCapabilitiesTest < ActiveSupport::TestCase
  setup do
    native_capabilities!
    @limner = limner!
    @muse, _ = agent("muse", clearance: "personal")
    policy!(nil, "display.*", "allow")
    @desk = display!("desk-trmnl", realm: "personal")
    @kitchen = display!("kitchen", realm: "household")
    @pocket = display!("pocket", model: "xteink_x3", realm: "personal")
  end

  def ask(capability, arguments, agent: @muse, realm: "household")
    as(agent, realm: realm) do
      Sentinel.submit!(agent: agent, capability: capability, arguments: arguments, reason: "display")
    end
  end

  def ask!(capability, arguments, **options)
    ask(capability, arguments, **options).tap { |request| assert_equal "completed", request.status, request.error.to_s }
  end

  test "sync! registers them at household, list and preview to read, the rest to act" do
    kinds = Capability.where("name LIKE 'display.%'").pluck(:name, :kind).to_h
    assert_equal({ "display.list" => "read", "display.show" => "act", "display.send" => "act", "display.clear" => "act",
                   "display.preview" => "read", "display.boards" => "read", "display.board.put" => "act",
                   "display.board.delete" => "act", "display.rotation.add" => "act", "display.rotation.remove" => "act" }, kinds)
  end

  test "display.list says which displays this clearance may post to, and only those say what they show" do
    displays = ask!("display.list", {}, realm: "household").result["displays"].index_by { |d| d["name"] }
    assert_equal %w[desk-trmnl kitchen pocket], displays.keys.sort
    assert_equal true, displays["kitchen"]["can_post"]
    assert_equal true, displays["desk-trmnl"]["can_post"]
    assert_equal "clock", displays["kitchen"]["showing"]

    displays = ask!("display.list", {}, realm: "personal").result["displays"].index_by { |d| d["name"] }
    assert_equal false, displays["kitchen"]["can_post"]
    assert_nil displays["kitchen"]["showing"]
  end

  test "display.show puts a post up at the request's clearance, and says when it appears" do
    result = ask!("display.show", { "displays" => %w[desk-trmnl kitchen], "title" => "Dinner at 7", "markdown" => "Pasta." }).result
    assert_equal 2, result["posts"].size
    assert result["posts"].all? { |p| p["appears_by"].present? && p["realm"] == "household" }
    assert_equal "Dinner at 7", Displays.now(@kitchen).title
  end

  test "display.show from a personal request is refused on a household screen" do
    request = ask("display.show", { "displays" => %w[kitchen], "title" => "Doctor", "markdown" => "x" }, realm: "personal")
    assert_equal "failed", request.status
    assert_match(/household display and this request is at personal/, request.error)
    assert_equal 0, DisplayPost.count
  end

  test "display.show wants exactly one kind of content and a known display" do
    assert_match(/exactly one of markdown, html, image/, ask("display.show", { "displays" => %w[kitchen], "title" => "x" }).error)
    assert_match(/no display nope/, ask("display.show", { "displays" => %w[nope], "title" => "x", "markdown" => "y" }).error)
  end

  test "display.send puts a document in a reader's post; a screen is not a reader" do
    result = ask!("display.send", { "displays" => %w[pocket], "title" => "Long read", "markdown" => "Once upon a time" }).result
    assert_equal "reader", result["posts"].first["role"]
    assert_equal [ "Long read" ], @pocket.posts.reader.live.pluck(:title)

    assert_match(/not a reader/, ask("display.send", { "displays" => %w[kitchen], "title" => "x", "markdown" => "y" }).error)
  end

  test "display.clear takes down only the agent's own posts, unless a person asks" do
    post = ask!("display.show", { "displays" => %w[kitchen], "title" => "Mine", "markdown" => "x" }).result["posts"].first
    other, _ = agent("skipsy")
    request = ask("display.clear", { "posts" => [ post["id"] ] }, agent: other)
    assert_match(/not yours/, request.error)

    ask!("display.clear", { "posts" => [ post["id"] ] })
    assert DisplayPost.find(post["id"]).cleared_at
    assert_equal "clock", Displays.now(@kitchen).source
  end

  test "display.preview draws without posting and hands back the picture" do
    request = ask!("display.preview", { "display" => "kitchen", "title" => "Look", "markdown" => "# Hello" })
    assert_equal({ "display" => "kitchen", "width" => 800, "height" => 480 }, request.result)
    assert_equal "image/png", request.images.first["mimeType"]
    assert_equal "png", @limner.last["format"]
    assert_includes @limner.last["source"]["html"], "<h1>Hello</h1>"
    assert_equal 0, DisplayPost.count
  end

  test "a grant can name which displays an agent may post to" do
    skipsy, _ = agent("skipsy", clearance: "personal")
    policy!(skipsy, "display.show", "allow", constraints: { "displays" => { "in" => %w[desk-trmnl] } })

    ask!("display.show", { "displays" => %w[desk-trmnl], "title" => "Yours", "markdown" => "x" }, agent: skipsy, realm: "personal")
    refused = ask("display.show", { "displays" => %w[desk-trmnl pocket], "title" => "Both", "markdown" => "x" }, agent: skipsy, realm: "personal")
    assert_equal "denied", refused.status
    assert_equal "constraint", refused.decided_by
    assert_equal 1, DisplayPost.where(author: skipsy).count
  end

  WIDGETS = [ { "type" => "stat", "label" => "Inbox", "value" => 12 }, { "type" => "list", "title" => "Pack", "items" => %w[passport] } ].freeze

  test "an agent makes a widget board, puts it in a rotation, and takes it out again" do
    board = ask!("display.board.put", { "name" => "trip", "title" => "Trip", "columns" => 2, "widgets" => WIDGETS }, realm: "personal").result["board"]
    assert_equal [ "trip", "widgets", "personal", "muse", [] ], board.values_at("name", "kind", "realm", "owner", "in_rotations")

    added = ask!("display.rotation.add", { "display" => "desk-trmnl", "board" => "trip", "seconds" => 120,
                                          "when" => { "from" => "07:00", "to" => "09:00" } }, realm: "personal").result
    assert_equal({ "board" => "trip", "seconds" => 120, "by" => "muse", "when" => { "from" => "07:00", "to" => "09:00" } }, added["slot"])

    listed = ask!("display.boards", { "mine" => true }, realm: "personal").result["boards"]
    assert_equal [ [ "trip", true, [ "desk-trmnl" ] ] ], listed.map { |b| b.values_at("name", "yours", "in_rotations") }

    ask!("display.rotation.remove", { "display" => "desk-trmnl", "board" => "trip" }, realm: "personal")
    assert_equal [], @desk.reload.rotation
    ask!("display.board.delete", { "name" => "trip" }, realm: "personal")
    assert_nil DisplayBoard.find_by(name: "trip")
  end

  test "another agent can neither change nor delete a board it did not make, nor take out a slot it did not add" do
    ask!("display.board.put", { "name" => "trip", "widgets" => WIDGETS }, realm: "personal")
    ask!("display.rotation.add", { "display" => "desk-trmnl", "board" => "trip" }, realm: "personal")
    skipsy, _ = agent("skipsy", clearance: "personal")
    policy!(skipsy, "display.*", "allow")

    assert_match(/belongs to muse/, ask("display.board.put", { "name" => "trip", "widgets" => WIDGETS }, agent: skipsy, realm: "personal").error)
    assert_match(/belongs to muse/, ask("display.board.delete", { "name" => "trip" }, agent: skipsy, realm: "personal").error)
    assert_match(/only they can take it out/, ask("display.rotation.remove", { "display" => "desk-trmnl", "board" => "trip" }, agent: skipsy, realm: "personal").error)
  end

  test "a bad widget is refused with what is wrong with it" do
    request = ask("display.board.put", { "name" => "trip", "widgets" => [ { "type" => "stat", "value" => 1 } ] }, realm: "personal")
    assert_equal "failed", request.status
    assert_match(/widget 1 needs a label/, request.error)
  end

  test "display.preview draws widgets without saving a board" do
    request = ask!("display.preview", { "display" => "desk-trmnl", "title" => "Trip", "widgets" => WIDGETS }, realm: "personal")
    assert_equal "image/png", request.images.first["mimeType"]
    assert_includes @limner.last["source"]["html"], "passport"
    assert_equal 0, DisplayBoard.count
  end

  test "display.show puts a board up live for a while, then the rotation comes back" do
    calendar = board!("calendar")
    Displays.set_rotation!(@desk, [ { "board" => "calendar", "seconds" => 300 } ])
    trip = ask!("display.board.put", { "name" => "trip", "widgets" => WIDGETS }, realm: "personal").result["board"]
    post = ask!("display.show", { "displays" => [ "desk-trmnl" ], "board" => "trip", "ttl" => 600 }, realm: "personal").result["posts"].first
    assert_equal [ "trip", "board" ], post.values_at("title", "content")

    showing = Displays.now(@desk)
    assert_equal "board:#{trip['id']}", showing.source
    assert showing.remaining <= 600
    assert_equal "board:#{calendar.id}", Displays.now(@desk, at: 11.minutes.from_now).source
  end

  test "a board post is refused for a board the request cannot see, and stands down if its board goes" do
    board!("diary", realm: "intimate")
    assert_match(/no board diary/, ask("display.show", { "displays" => [ "desk-trmnl" ], "board" => "diary" }, realm: "personal").error)

    ask!("display.board.put", { "name" => "trip", "widgets" => WIDGETS }, realm: "personal")
    ask!("display.show", { "displays" => [ "desk-trmnl" ], "board" => "trip" }, realm: "personal")
    ask!("display.board.delete", { "name" => "trip" }, realm: "personal")
    assert_equal "clock", Displays.now(@desk).source
  end

  test "display.clear with a display takes down only your own live posts there, and display.list shows their ids" do
    mine = ask!("display.show", { "displays" => [ "desk-trmnl" ], "title" => "Hi", "markdown" => "hi" }, realm: "personal").result["posts"].first
    skipsy, _ = agent("skipsy", clearance: "personal")
    policy!(skipsy, "display.*", "allow")
    theirs = ask!("display.show", { "displays" => [ "desk-trmnl" ], "title" => "Yo", "markdown" => "yo" }, agent: skipsy, realm: "personal").result["posts"].first

    listed = ask!("display.list", {}, realm: "personal").result["displays"].find { |d| d["name"] == "desk-trmnl" }["posts"]
    assert_equal [ [ mine["id"], true ], [ theirs["id"], false ] ], listed.map { |p| p.values_at("id", "yours") }

    cleared = ask!("display.clear", { "display" => "desk-trmnl" }, realm: "personal").result["cleared"]
    assert_equal [ mine["id"] ], cleared.map { |p| p["id"] }
    assert DisplayPost.find(theirs["id"]).live?
    assert_match(/give posts or a display/, ask("display.clear", {}, realm: "personal").error)
  end
end
