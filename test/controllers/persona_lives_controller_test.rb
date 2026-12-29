require "test_helper"

# A persona's life over HTTP (PersonaLife): kat reads it, moves the chew in
# conversation, and imports the life it kept before hob did.
class PersonaLivesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @mel = persona("mel")
    @mel.update!(life: { "instruction" => "beats", "realm" => "personal" })
  end

  test "import fills an empty life once, and show reads it back" do
    post "/v1/personas/mel/life/import", params: {
      diary: [ { entry: "made soup", at: "2026-11-18T08:00:00Z", lane: "kitchen" },
               { entry: "misha ate a sock", at: "2026-11-19T08:00:00Z" } ],
      mood: { disposition: "rar", obsession: "soup", at: "2026-11-19T08:00:00Z" },
      chew: { subject: "the strike", from: "paper", take: "it's bad",
              notes: [ { note: "read it", at: "2026-11-15T08:00:00Z" }, { note: "worse", at: "2026-11-17T08:00:00Z" } ],
              picked_up_at: "2026-11-15T08:00:00Z", moved_at: "2026-11-17T08:00:00Z" }
    }, headers: auth, as: :json
    assert_response :created
    assert_equal [ "made soup", "misha ate a sock" ], body["diary"].map { |d| d["entry"] }
    assert_equal "kitchen", body["diary"].first["lane"]
    assert_equal "soup", body["mood"]["obsession"]
    assert_equal [ "read it", "worse" ], body["chew"]["notes"].map { |n| n["note"] }
    assert_equal "2026-11-17T08:00:00Z", body["chew"]["moved_at"]

    post "/v1/personas/mel/life/import", params: { diary: [ { entry: "again" } ] }, headers: auth, as: :json
    assert_response :unprocessable_entity
    assert_match(/already has a diary/, body["error"])

    get "/v1/personas/mel/life", headers: auth
    assert_response :ok
    assert_equal 2, body["diary"].size
  end

  test "a chew moves from a conversation" do
    post "/v1/personas/mel/life/chew", params: { move: "pick_up", subject: "kerbal docking", note: "it wobbles" },
                                       headers: auth, as: :json
    assert_response :ok
    assert_equal "kerbal docking", body["chew"]["subject"]

    post "/v1/personas/mel/life/chew", params: { move: "spit_out" }, headers: auth, as: :json
    assert_nil body["chew"]
    post "/v1/personas/mel/life/chew", params: { move: "chew", note: "x" }, headers: auth, as: :json
    assert_response :unprocessable_entity
  end

  test "a key below the life's realm reads none of it and writes none of it" do
    Clearance.with("personal") { PersonaLife.new(@mel).write_diary!("private beat") }
    token = ApiKey.issue!(principal: @principal, surface: "low", default_clearance: "household")
    get "/v1/personas/mel/life", headers: { "Authorization" => "Bearer #{token}" }
    assert_response :ok
    assert_empty body["diary"]
    post "/v1/personas/mel/life/chew", params: { move: "pick_up", subject: "x" },
                                       headers: { "Authorization" => "Bearer #{token}" }, as: :json
    assert_response :unprocessable_entity
  end

  test "a lane kept upstairs reaches kat's intimate key and not a personal one" do
    @mel.update!(life: @mel.life.merge("beats" => { "kitchen" => [ "cook" ], "upstairs" => [ "go up" ] },
                                       "lane_realms" => { "upstairs" => "intimate" }))
    life = PersonaLife.new(@mel)
    Clearance.with("personal") do
      life.write_diary!("made soup", lane: "kitchen", at: 2.hours.ago)
      life.set_mood!(disposition: "floury", at: 2.hours.ago)
    end
    Clearance.with("intimate") do
      life.write_diary!("on the stairs", lane: "upstairs", at: 1.hour.ago, realm: "intimate")
      life.set_mood!(disposition: "flushed", at: 1.hour.ago, realm: "intimate")
    end

    get "/v1/personas/mel/life", headers: auth
    assert_equal [ "made soup", "on the stairs" ], body["diary"].map { |d| d["entry"] }
    assert_equal "flushed", body["mood"]["disposition"]

    token = ApiKey.issue!(principal: @principal, surface: "parlour", default_clearance: "personal")
    get "/v1/personas/mel/life", headers: { "Authorization" => "Bearer #{token}" }
    assert_equal [ "made soup" ], body["diary"].map { |d| d["entry"] }
    assert_equal "floury", body["mood"]["disposition"]
  end

  test "a surface opens a room of hers, a push keeps it, and closing it leaves the conversation" do
    post "/v1/personas/mel/life/rooms", params: { title: "the shed" }, headers: auth, as: :json
    assert_response :created
    id = response.parsed_body["conversation"]
    assert_equal [ [ id, "the shed" ] ], response.parsed_body["rooms"].map { |r| r.values_at("conversation", "title") }
    post "/v1/personas/mel/life/rooms", params: { conversation: id }, headers: auth, as: :json
    assert_equal [ id ], @mel.reload.life["rooms"], "opened once"

    patch "/v1/personas/mel", params: { life: { instruction: "new beats", rooms: [ "elsewhere" ] } }, headers: auth, as: :json
    assert_response :ok
    assert_equal [ id ], @mel.reload.life["rooms"]
    get "/v1/personas/mel/life", headers: auth
    assert_equal [ "the shed" ], response.parsed_body["rooms"].pluck("title")

    delete "/v1/personas/mel/life/rooms/#{id}", headers: auth
    assert_response :ok
    assert_empty @mel.reload.life["rooms"]
    get "/v1/conversations/#{id}", headers: auth
    assert_response :ok
  end

  test "a persona push carries the life but keeps her home" do
    @mel.update!(life: @mel.life.merge("home" => "conv-1"))
    patch "/v1/personas/mel", params: { life: { instruction: "new beats", dial: "daily", home: "elsewhere",
                                                beats: { kitchen: [ "cook" ], upstairs: [ "go up" ] }, odds: { "0-5": 0.3 },
                                                lane_realms: { upstairs: "intimate" } } },
                              headers: auth, as: :json
    assert_response :ok
    life = @mel.reload.life
    assert_equal "new beats", life["instruction"]
    assert_equal "daily", life["dial"]
    assert_equal "conv-1", life["home"]
    assert_equal({ "kitchen" => [ "cook" ], "upstairs" => [ "go up" ] }, life["beats"])
    assert_equal({ "upstairs" => "intimate" }, life["lane_realms"])
    assert_equal({ "0-5" => 0.3 }, life["odds"])
  end

  test "a push carries wakes and a budget, and show says what is spent" do
    patch "/v1/personas/mel", params: { life: { instruction: "beats", wakes: { gap_minutes: 30, per_day: 4, delay_minutes: 2 },
                                                budget: { tokens_per_day: 500 }, sleep: { bedtime: 6, pass_out_after: 3 } } },
                              headers: auth, as: :json
    assert_response :ok
    life = @mel.reload.life
    assert_equal({ "bedtime" => 6, "pass_out_after" => 3 }, life["sleep"], "a push that drops it turns her sleep off")
    assert_equal({ "gap_minutes" => 30, "per_day" => 4, "delay_minutes" => 2 }, life["wakes"])
    assert_equal({ "tokens_per_day" => 500 }, life["budget"])

    UsageEvent.create!(ref: "persona/mel/life", created_at: 1.hour.ago, units: { "input_tokens" => 200, "output_tokens" => 40 })
    get "/v1/personas/mel/life", headers: auth
    assert_equal({ "tokens_per_day" => 500, "spent_24h" => 240, "over" => false }, body["budget"])
  end

  test "a push carries the window, and one that doesn't read is refused" do
    push = ->(window) do
      patch "/v1/personas/mel", params: { life: { instruction: "beats", realm: "personal", window: window } }, headers: auth, as: :json
    end
    push.call({ console: "jenner-jetkvm", odds: 4, realm: "intimate" })
    assert_response :success
    assert_equal({ "console" => "jenner-jetkvm", "odds" => 4, "realm" => "intimate" }, @mel.reload.life["window"])

    push.call({ console: "jenner-jetkvm", often: true })
    assert_response :unprocessable_entity
    assert_equal 4, @mel.reload.life.dig("window", "odds")
  end

  test "a push carries her bent and her routines, and one that doesn't read is refused" do
    push = ->(life) do
      patch "/v1/personas/mel", headers: auth, as: :json,
                                params: { life: { instruction: "beats", realm: "personal", beats: { book: [ "The book." ], cats: [ "A crime." ] } }.merge(life) }
    end
    push.call({ bent: { lanes: %w[book], share: 0.6 }, routines: { max: 4 } })
    assert_response :success
    assert_equal({ "lanes" => %w[book], "share" => 0.6 }, @mel.reload.life["bent"])
    assert_equal({ "max" => 4 }, @mel.life["routines"])

    push.call({ bent: { lanes: %w[attic] } })
    assert_response :unprocessable_entity
    assert_equal %w[book], @mel.reload.life.dig("bent", "lanes")
  end

  test "a push sets where her folded rooms are kept word for word, and refuses a name that is not one" do
    fold = { instruction: "THE FOLD.", about: "principal:tester", quiet_hours: 6, log: "mel-rooms" }
    patch "/v1/personas/mel", params: { life: { instruction: "beats", realm: "personal", fold: fold } }, headers: auth, as: :json
    assert_response :ok
    assert_equal "mel-rooms", @mel.reload.life.dig("fold", "log")

    patch "/v1/personas/mel", params: { life: { instruction: "beats", realm: "personal", fold: fold.merge(log: "Not A Name") } },
                              headers: auth, as: :json
    assert_response :unprocessable_entity
    assert_equal "mel-rooms", @mel.reload.life.dig("fold", "log")
  end
end
