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
    kinds = Capability.where(name: %w[display.list display.show display.send display.clear display.preview]).pluck(:name, :kind).to_h
    assert_equal({ "display.list" => "read", "display.show" => "act", "display.send" => "act", "display.clear" => "act",
                   "display.preview" => "read" }, kinds)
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
end
