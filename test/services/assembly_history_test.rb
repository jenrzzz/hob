require "test_helper"

# The history stage's budget never cuts a tool exchange in half, earlier
# turns' tool results are shortened (MELUZINA.md, "The Discord bridge"), and
# from one request to the next history only grows at its end, so a provider
# reads the rest of it from cache (MEMORY.md, "What a provider caches").
class AssemblyHistoryTest < ActiveSupport::TestCase
  setup do
    @convo = conversation(realm: "personal")
    @head = nil
  end

  def say(role, content, kind: "text", meta: {}, attachments: [])
    @head = MessageNode.append!(conversation: @convo, parent_hash: @head&.content_hash, role: role, content: content,
                                kind: kind, meta: meta, attachments: attachments)
  end

  def search_round(id, result)
    say("assistant", JSON.generate("id" => id, "name" => "recall_archive", "arguments" => { "query" => "heilung" }),
        kind: "tool_call", meta: { "tool_call_id" => id, "stop_reason" => "tool_use" })
    say("user", result, kind: "tool_result", meta: { "tool_call_id" => id })
  end

  def history(budget, personas: [])
    preset = Preset.create_with(name: "H", stages: [ { "name" => "history", "enabled" => true, "budget" => budget } ])
                   .find_or_create_by!(key: "h#{budget}")
    Assembly::Pipeline.new(conversation: @convo, head: @head, preset: preset, personas: personas).assemble.messages
  end

  test "for a persona that is also an agent, each image in history is named by its digest; for others it is not" do
    digest = "sha256:#{'a' * 64}"
    image = { "type" => "image", "media_type" => "image/png", "digest" => digest, "size" => 10 }
    say("user", "look at her", attachments: [ image ])
    say("user", "", attachments: [ image, image.merge("digest" => "sha256:#{'b' * 64}") ])

    plain = history(1_000, personas: [ persona("plain") ])
    assert_equal [ "look at her", "" ], plain.map { |m| m["content"] }

    mel = persona("mel")
    mel.update!(tools: { "agent" => agent("meluzina", clearance: "personal").first.name })
    labelled = history(1_001, personas: [ mel ])
    assert_equal "look at her\n[image #{digest}]", labelled.first["content"]
    assert_equal "[image #{digest}]\n[image sha256:#{'b' * 64}]", labelled.last["content"]
    assert_equal 2, labelled.last["attachments"].size
  end

  test "the turn in progress is kept whole, however much its tool rounds cost, and costs the earlier turns nothing" do
    say("user", "earlier line")
    say("assistant", "earlier reply")
    say("user", "remember heilung?")
    before = history(1_000).map { |m| m["content"] }
    search_round("t1", "x" * 20_000)
    search_round("t2", "y" * 20_000)

    messages = history(1_000)
    assert_equal %w[user assistant user assistant tool assistant tool], messages.map { |m| m["role"] }
    assert_equal before, messages.first(3).map { |m| m["content"] }, "what was said before the loop is still in sight"
    assert_equal 20_000, messages.last["content"].length, "the current turn's results are not shortened"
  end

  test "earlier turns leave a stride at a time, so between strides history only grows at its end" do
    seen = []
    32.times do |i|
      say("user", "line #{i} ".ljust(40, "."))
      seen << history(400).map { |m| m["content"] }
      say("assistant", "reply #{i} ".ljust(40, "."))
    end
    # Ten tokens a line: the budget holds twenty turns, and a stride is five.
    starts = seen.map { |messages| messages.first[/line \d+/] }
    assert_equal [ "line 0", "line 5", "line 10", "line 15" ], starts.uniq
    assert_equal [ 21, 5, 5, 1 ], starts.chunk_while { |a, b| a == b }.map(&:size), "it stays put for a stride's worth of talk"
    seen.each_cons(2) do |earlier, later|
      next unless earlier.first == later.first

      assert_equal earlier, later.first(earlier.size), "nothing above the new lines changed"
    end
    assert seen.all? { |messages| messages.size <= 41 }, "the earlier turns stay within the budget"
  end

  test "history is marked for the cache at its last message and at the line he spoke before it" do
    say("user", "one")
    assert_equal [ "one" ], history(8_000).select { |m| m["cache"] }.map { |m| m["content"] }
    say("assistant", "two")
    say("user", "three")
    assert_equal %w[one three], history(8_000).select { |m| m["cache"] }.map { |m| m["content"] },
                 "a new turn: the line that opened the one before it, which that turn's requests ended on"
    search_round("t1", "found it")
    assert_equal [ "three", "found it" ], history(8_000).select { |m| m["cache"] }.map { |m| m["content"] },
                 "a tool round: the line that opened this turn, and the result"
  end

  test "a finished turn's results are shortened, and everything up to the line that opened it reads as before" do
    say("user", "hello")
    say("assistant", "hi")
    say("user", "remember heilung?")
    search_round("t1", "z" * 5_000)
    during = history(8_000)
    say("assistant", "march 2021")
    say("user", "yes that")
    after = history(8_000)

    assert_equal 5_000, during.last["content"].length
    assert_operator after.find { |m| m["role"] == "tool" }["content"].length, :<, 500
    opened = during.index { |m| m["content"] == "remember heilung?" }
    assert_equal during.first(opened + 1).map { |m| m.except("cache") }, after.first(opened + 1).map { |m| m.except("cache") }
    assert during[opened]["cache"] && after[opened]["cache"], "and both requests are marked there"
  end

  test "older turns start at a spoken line and their tool results are shortened" do
    say("user", "f" * 8_000)
    say("assistant", "hi")
    say("user", "remember heilung?")
    search_round("t1", "z" * 5_000)
    say("assistant", "you said, march 2021: heilung live would fix me")
    say("user", "yes that")

    messages = history(100_000)
    assert_equal "f" * 8_000, messages.first["content"]
    shortened = messages.find { |m| m["role"] == "tool" }["content"]
    assert_operator shortened.length, :<, 500
    assert_match(/5000 characters; used in an earlier reply/, shortened)

    tight = history(1_200)
    assert_equal "remember heilung?", tight.first["content"], "the cut lands where he spoke, not on the tool result"
    assert_equal "yes that", tight.last["content"]
  end

  test "a conversation that fits keeps its opening greeting" do
    say("assistant", "rar")
    say("user", "meow")
    assert_equal %w[rar meow], history(8_000).map { |m| m["content"] }
  end
end
