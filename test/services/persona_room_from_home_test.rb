require "test_helper"

# A stretch of her home given a room of its own (MELUZINA.md, "A room from
# the home"): `keep_as_room`, in a turn in her home.
class PersonaRoomFromHomeTest < ActiveSupport::TestCase
  LIFE = {
    "instruction" => "Write the next beat of her life.", "realm" => "personal", "zone" => "America/Chicago",
    "odds" => { "0-23" => 0.0 }, "min_gap_minutes" => 180, "dial" => "off"
  }.freeze
  T0 = Time.utc(2026, 12, 28, 6, 0)

  setup do
    @home = conversation(realm: "intimate")
    @mel = persona("mel")
    @mel.update!(life: LIFE.merge("home" => @home.id))
  end

  def say(role, text, at:, kind: "text", meta: {})
    branch = @home.branch
    node = MessageNode.append!(conversation: @home, parent_hash: branch.head_hash, role: role, content: text, kind: kind, meta: meta)
    node.update_columns(created_at: at)
    branch.advance!(node)
    node
  end

  def played!
    say("user", "did you eat", at: T0)
    say("assistant", "soup. it became a stew", at: T0 + 1.minute)
    @first = say("user", "The tide is out. You find a door in the marsh.", at: T0 + 1.hour)
    say("assistant", "{\"id\":\"t1\",\"name\":\"recall\",\"arguments\":{}}", at: T0 + 61.minutes, kind: "tool_call")
    say("assistant", "i take my shoes off first. obviously", at: T0 + 62.minutes, meta: { "reasoning" => "hm", "slip" => "x1" })
    @last = say("user", "It opens on salt and “old light”.", at: T0 + 63.minutes)
  end

  def turn(content, **arguments)
    @fake.call_tools([ { id: "k1", name: "keep_as_room", arguments: arguments } ])
    @fake.reply("done. it has a door now")
    ChatTurn.new(conversation: @home, branch: @home.branch, persona: @mel, content: content).call
  end

  def rooms = PersonaLife.new(@mel.reload).rooms

  def lines(room) = Clearance.with("intimate") { room.branch.timeline }

  test "she lifts a stretch of her home into a room: the lines as they were said, and none taken away" do
    played!
    before = @home.branch.timeline.size
    turn("that was good. give it a room", title: "the salt marsh", from: "the tide is out")

    assert_includes @fake.calls.first.tools.map { |t| t["name"] }, "keep_as_room"
    room = rooms.sole
    assert_equal [ "the salt marsh", "intimate", @home.surface, "chat" ], [ room.title, room.realm, room.surface, room.kind ]
    copied = lines(room)
    assert_equal [ "The tide is out. You find a door in the marsh.", "i take my shoes off first. obviously", "It opens on salt and “old light”." ],
                 copied.map(&:content), "from the line named up to now, without tool traffic or the line that asked"
    assert_equal %w[user assistant user], copied.map(&:role)
    assert_equal [ T0 + 1.hour, T0 + 62.minutes, T0 + 63.minutes ], copied.map(&:created_at), "said when they were said"
    assert_equal({ "conversation" => @home.id, "node" => @first.content_hash }, copied.first.meta["from"])
    assert_equal "x1", copied.second.meta["slip"], "what a line was tagged with comes along"
    refute copied.second.meta.key?("reasoning")
    assert_operator @home.branch.reload.timeline.size, :>, before, "the home only grew"
    assert_includes @home.branch.timeline.map(&:content), "The tide is out. You find a door in the marsh."

    result = JSON.parse(@home.branch.timeline.find(&:tool_result?).content)
    assert_equal [ "the salt marsh", 3 ], result.values_at("room", "lines")
  end

  test "a stretch may end before now, and is named by words she can see" do
    played!
    say("assistant", "ok bed. rar", at: T0 + 3.hours)
    turn("room it", title: "the marsh", from: "The tide is out", to: "it opens on salt and \"old light\"")
    assert_equal 3, lines(rooms.sole).size, "curly quotes and case are not held against her"
  end

  test "words that are not there, a stretch backwards, or no name make no room and say why" do
    played!
    [ { title: "x", from: "the dragon lands" }, { title: "x", from: "It opens on salt", to: "The tide is out" },
      { title: " ", from: "The tide is out" }, { title: "x", from: "the" } ].each do |arguments|
      turn("room it", **arguments)
      assert_empty rooms, arguments.inspect
      assert JSON.parse(@home.branch.timeline.select(&:tool_result?).last.content)["error"].present?
    end
  end

  test "it is offered in her home only" do
    played!
    turn("room it", title: "the marsh", from: "The tide is out")
    room = rooms.sole
    @fake.reply("mm")
    ChatTurn.new(conversation: room, branch: room.branch, persona: @mel, content: "and then?").call
    refute_includes Array(@fake.calls.last.tools).map { |t| t["name"] }, "keep_as_room"
  end
end
