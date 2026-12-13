require "test_helper"

# The door on a persona's dreams (DreamDoor): left out for anyone else
# unless a person opens it for one request, and she is told.
class DreamDoorTest < ActionDispatch::IntegrationTest
  OPEN = { "X-Hob-Dreams" => "open" }.freeze

  setup do
    @mel = persona("mel")
    @mel.update!(life: { "instruction" => "Write the next beat of her life.", "realm" => "personal" },
                 memory: { "recall" => true, "tools" => true })
    @life = PersonaLife.new(@mel)
    @me = @mel.memory_entity
    Clearance.with("personal") do
      @dream = Memory.remember!(about: @me, author: @me, kind: "dream", body: "the ladle decides everything", realm: "personal",
                                source: { "via" => "dream", "style" => "late", "seeds" => [ "x" ] })
      @note = Memory.remember!(about: @me, author: @me, body: "the ladle is in the drawer", realm: "personal")
      @log = Memory.remember!(about: @me, author: @me, kind: "sleep", body: "A dream, late in the night: kept 1.", realm: "personal",
                              source: { "via" => "dream", "style" => "late", "seed" => "old", "outcome" => "kept", "kept" => 1,
                                        "dose" => "medium", "reached" => [ "recall_archive/c1" ] })
    end
  end

  def door_lines
    Clearance.with("personal") { DreamDoor.lines(@life, since: nil) }
  end

  test "her dreams are left out of what a person recalls, and refused by id, until the door is opened" do
    post "/v1/memory/recall", headers: auth, as: :json, params: { query: "ladle decides", persona: "mel" }
    assert_equal [ @note.id ], body["observations"].map { |o| o["id"] }
    get "/v1/memory/file", headers: auth, params: { persona: "mel", about: "persona:mel" }
    assert_equal [ @note.id, @log.id ].sort, body["observations"].map { |o| o["id"] }.sort
    get "/v1/memory/observations/#{@dream.id}", headers: auth
    assert_response :unprocessable_entity
    assert_match(/is a dream, and dreams are hers.*X-Hob-Dreams: open/, body["error"])
    refute_match(/ladle/, response.body)
    assert_empty door_lines, "nothing was read, so nothing is logged"

    post "/v1/memory/recall", headers: auth(OPEN), as: :json, params: { query: "ladle decides", persona: "mel" }
    assert_includes body["observations"].map { |o| o["id"] }, @dream.id
    get "/v1/memory/observations/#{@dream.id}", headers: auth(OPEN)
    assert_response :ok
    assert_equal "the ladle decides everything", body["body"]
    assert_equal 1, door_lines.size, "one line for the one sitting"
    assert_match(/\ATester opened the door: 2 dreams, of \w+ \d+, at \w+ \d+ \d\d:\d\d UTC\.\z/, door_lines.first)

    post "/v1/memory/recall", headers: auth, as: :json, params: { query: "ladle decides", persona: "mel" }
    assert_equal [ @note.id ], body["observations"].map { |o| o["id"] }, "nothing stays open"
  end

  test "a night's log shows that she slept and how it ended, not what it grew from" do
    get "/v1/memory/observations/#{@log.id}", headers: auth
    assert_response :ok
    assert_equal "A dream, late in the night: kept 1.", body["body"]
    assert_equal "kept", body.dig("provenance", "outcome")
    %w[seed dose reached].each { |key| assert_nil body.dig("provenance", key), key }

    get "/v1/memory/observations/#{@log.id}", headers: auth(OPEN)
    assert_equal "medium", body.dig("provenance", "dose")
  end

  test "a dream is not corrected from outside, and a surface speaking for her is not a reader" do
    post "/v1/memory/observations/#{@dream.id}/supersede", headers: auth(OPEN), as: :json, params: { body: "it decided nothing" }
    assert_response :unprocessable_entity
    assert_match(/a dream is not corrected/, body["error"])

    surface = Principal.create!(name: "kat-surface", kind: "surface", max_clearance: "intimate")
    token = ApiKey.issue!(principal: surface, surface: "kat", default_clearance: "intimate")
    post "/v1/memory/recall", headers: { "Authorization" => "Bearer #{token}" }, as: :json,
                              params: { query: "ladle decides", persona: "mel" }
    assert_includes body["observations"].map { |o| o["id"] }, @dream.id
    assert_empty door_lines
  end

  test "a dream's conversation opens only to a person who asks, and her next beat says it was opened" do
    @fake.call_tools([ { id: "k1", name: "dream", arguments: { image: "a corridor of wet doors" } } ])
    @fake.reply("the doors breathe")
    report = PersonaLife::Dream.new(@life, style: "early", seed: "none").run!
    id = report.result.conversation.id

    [ "/v1/conversations/#{id}", "/v1/completions/#{id}" ].each do |path|
      get path, headers: auth
      assert_response :forbidden, path
      refute_match(/wet doors/, response.body)
    end
    get "/v1/conversations", headers: auth, params: { kind: "pipeline" }
    assert_includes body.map { |c| c["id"] }, id, "that it ran is not behind the door"

    get "/v1/conversations/#{id}", headers: auth(OPEN)
    assert_response :ok
    assert_match(/Tester opened the door: a dream as it ran/, door_lines.last)

    prompt = Clearance.with("personal") { PersonaLife::Beat.new(@life, now: Time.current, rng: Random.new(1)).prompt }
    assert_match(/THE DOOR - while you were elsewhere:\n- Tester opened the door: a dream as it ran/, prompt)

    agent = Principal.create!(name: "skipsy", kind: "agent", max_clearance: "personal")
    Current.set(principal: agent, dreams_open: true) do
      assert DreamDoor.shut?, "an agent has no door to open"
    end
  end
end
