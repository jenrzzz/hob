require "test_helper"

# Displays as a person manages them (DISPLAY.md, "People: admin and API"):
# what each shows, its rotation, a board brought up for a while, posts taken
# down, and the boards themselves. The admin pages and the API the companion
# app uses do the same things.
class DisplayManagementTest < ActionDispatch::IntegrationTest
  PNG = "\x89PNG\r\n\x1A\n".b

  setup do
    admin_signing_in!
    @limner = limner!
    @desk = display!("desk-trmnl", realm: "personal")
    @calendar = board!("calendar")
    @clock = board!("big-clock")
    @secret = board!("secret", realm: "intimate")
    Displays.set_rotation!(@desk, [ { "board" => "calendar", "seconds" => 300 }, { "board" => "big-clock", "seconds" => 300 } ])
  end

  teardown { admin_signed_out! }

  def rotation
    @desk.reload.rotation.map { |slot| slot["board"] }
  end

  test "API: a display says what it shows, its rotation, its posts and the boards it could show" do
    get "/v1/displays", headers: auth
    desk = body.sole
    assert_equal true, desk["open"]
    assert_includes %w[calendar big-clock], desk.dig("showing", "board")
    assert_equal true, desk.dig("showing", "rotates")
    assert_nil desk["rotation"], "the list is brief"

    get "/v1/displays/#{@desk.id}", headers: auth
    assert_equal %w[calendar big-clock], body["rotation"].map { |slot| slot["board"] }
    assert_equal 1, body["rotation"].count { |slot| slot["on"] }
    assert_equal %w[big-clock calendar], body["boards"].map { |board| board["name"] }, "not the one above its realm"
    assert_equal [], body["posts"]
  end

  test "API: a key below a display's realm is told it is there and nothing on it" do
    lower = ApiKey.issue!(principal: @principal, surface: "phone", default_clearance: "household")
    headers = { "Authorization" => "Bearer #{lower}" }
    get "/v1/displays/#{@desk.id}", headers: headers
    assert_equal false, body["open"]
    assert_nil body["showing"]
    assert_nil body["rotation"]

    put "/v1/displays/#{@desk.id}/rotation", params: { rotation: [] }, headers: headers, as: :json
    assert_response :forbidden
    get "/v1/displays/#{@desk.id}/frame", headers: headers
    assert_response :forbidden
    assert_equal %w[calendar big-clock], rotation
  end

  test "API: the rotation is put whole, in order, and refuses a board the display may not show" do
    put "/v1/displays/#{@desk.id}/rotation", headers: auth, as: :json, params: { rotation: [
      { board: "big-clock", seconds: 120, when: { days: %w[mon tue], from: "09:00", to: "17:00" }, on: true, kind: "view" },
      { board: "calendar", seconds: 600 }
    ] }
    assert_response :ok
    assert_equal [ { "board" => "big-clock", "seconds" => 120, "when" => { "days" => %w[mon tue], "from" => "09:00", "to" => "17:00" } },
                   { "board" => "calendar", "seconds" => 600 } ], @desk.reload.rotation
    assert_equal %w[big-clock calendar], body["rotation"].map { |slot| slot["board"] }

    put "/v1/displays/#{@desk.id}/rotation", params: { rotation: [ { board: "secret", seconds: 300 } ] }, headers: auth, as: :json
    assert_response :forbidden
    put "/v1/displays/#{@desk.id}/rotation", params: { rotation: [ { board: "calendar", seconds: 5 } ] }, headers: auth, as: :json
    assert_response :unprocessable_entity
    assert_equal %w[big-clock calendar], rotation

    put "/v1/displays/#{@desk.id}/rotation", params: { rotation: [] }, headers: auth, as: :json
    assert_equal "clock", body.dig("showing", "kind")
  end

  test "API: a board is shown for a while instead of the rotation, the last asked for wins, and taking it down brings the rotation back" do
    post "/v1/displays/#{@desk.id}/show", params: { board: "calendar", ttl: 600 }, headers: auth, as: :json
    assert_response :ok
    post "/v1/displays/#{@desk.id}/show", params: { board: "big-clock", ttl: 600 }, headers: auth, as: :json
    assert_equal [ "big-clock", "big-clock", false ], body["showing"].values_at("title", "board", "rotates")
    assert_equal [ "big-clock" ], body["posts"].map { |post| post["title"] }
    assert_in_delta 600, body.dig("showing", "remaining"), 2

    post "/v1/displays/#{@desk.id}/next", headers: auth, as: :json
    assert_response :unprocessable_entity, "a post is up: there is no next"

    post "/v1/displays/#{@desk.id}/show", params: { board: "secret" }, headers: auth, as: :json
    assert_response :forbidden

    delete "/v1/displays/#{@desk.id}/posts/#{body_of_post}", headers: auth
    assert_response :ok
    assert_equal true, body.dig("showing", "rotates")
    assert_equal [], body["posts"]
  end

  def body_of_post
    @desk.posts.live.sole.id
  end

  test "API: a person is not held to an agent's posts per hour" do
    (Displays::POSTS_PER_HOUR + 2).times do
      post "/v1/displays/#{@desk.id}/show", params: { board: "calendar", ttl: 60 }, headers: auth, as: :json
      assert_response :ok
    end
  end

  test "API: next moves the rotation on to its other board" do
    get "/v1/displays/#{@desk.id}", headers: auth
    before = body.dig("showing", "board")
    post "/v1/displays/#{@desk.id}/next", headers: auth, as: :json
    assert_response :ok
    assert_equal (%w[calendar big-clock] - [ before ]).sole, body.dig("showing", "board")
  end

  test "API: the frame is a PNG of what it shows, or of a board it could show, and is not sent twice" do
    get "/v1/displays/#{@desk.id}/frame", headers: auth
    assert_response :ok
    assert_equal "image/png", response.media_type
    assert response.body.b.start_with?(PNG)
    assert_equal [ 800, 480 ], response.body.b.byteslice(16, 8).unpack("NN")

    get "/v1/displays/#{@desk.id}/frame", headers: auth.merge("If-None-Match" => response.headers["ETag"])
    assert_response :not_modified

    get "/v1/displays/#{@desk.id}/frame", params: { board: "big-clock" }, headers: auth
    assert_response :ok
    get "/v1/displays/#{@desk.id}/frame", params: { board: "secret" }, headers: auth
    assert_response :not_found
  end

  test "API: boards are listed, made, changed and deleted" do
    get "/v1/display_boards", headers: auth
    assert_equal %w[big-clock calendar secret], body.map { |board| board["name"] }
    calendar = body.find { |board| board["name"] == "calendar" }
    assert_equal [ %w[desk-trmnl], [ "desk-trmnl" ] ], [ calendar["in_rotations"], calendar["screens"].map { |screen| screen["name"] } ]
    assert_equal [], body.find { |board| board["name"] == "secret" }["screens"]

    put "/v1/display_boards/note", params: { kind: "html", realm: "household", config: { markdown: "# Bins\nThursday." } }, headers: auth, as: :json
    assert_response :ok
    assert_equal [ "html", "household", "tester" ], body.values_at("kind", "realm", "owner")

    put "/v1/display_boards/note", params: { config: { markdown: "# Bins\nFriday." }, stale_after: 3600 }, headers: auth, as: :json
    assert_equal [ "# Bins\nFriday.", 3600, "household" ], [ body.dig("config", "markdown"), body["stale_after"], body["realm"] ]

    put "/v1/display_boards/note", params: { kind: "view" }, headers: auth, as: :json
    assert_response :unprocessable_entity
    put "/v1/display_boards/other", params: { config: { view: "clock" } }, headers: auth, as: :json
    assert_response :unprocessable_entity, "a new board needs a kind"
    put "/v1/display_boards/broken", params: { kind: "view", config: { view: "nope" } }, headers: auth, as: :json
    assert_response :unprocessable_entity

    delete "/v1/display_boards/calendar", headers: auth
    assert_response :ok
    assert_equal %w[big-clock], rotation
    get "/v1/display_boards/calendar", headers: auth
    assert_response :not_found
  end

  test "API: a picture's bytes are left out of a board, and kept when it is put back without them" do
    image = Base64.strict_encode64("\x89PNG fake".b)
    put "/v1/display_boards/photo", params: { kind: "image", config: { data: image, media_type: "image/png" } }, headers: auth, as: :json
    assert_response :ok
    assert_nil body.dig("config", "data")

    put "/v1/display_boards/photo", params: { config: body["config"].merge("mode" => "threshold") }, headers: auth, as: :json
    assert_response :ok
    assert_equal [ image, "threshold" ], DisplayBoard.find_by!(name: "photo").config.values_at("data", "mode")
  end

  test "API: an agent's key manages nothing here" do
    _, token = agent("muse")
    get "/v1/displays/#{@desk.id}", headers: { "Authorization" => "Bearer #{token}" }
    assert_response :forbidden
    delete "/v1/display_boards/calendar", headers: { "Authorization" => "Bearer #{token}" }
    assert_response :forbidden
  end

  test "admin: the display's page shows its frame, its rotation and the boards to add" do
    admin_sign_in
    get "/admin/displays"
    assert_select "a[href=?]", admin_display_path(@desk)
    assert_select "img[src^=?]", admin_display_frame_path(@desk)

    get "/admin/displays/#{@desk.id}"
    assert_response :ok
    assert_select "h2", /Showing: (calendar|big-clock)/
    assert_select "tr.on", 1
    assert_select "select[name=board] option", text: /secret/, count: 0
    assert_select "form[action=?]", admin_display_next_path(@desk)

    get "/admin/displays/#{@desk.id}/frame"
    assert_equal "image/png", response.media_type
    get "/admin/displays/#{@desk.id}/frame", params: { board: "big-clock" }
    assert response.body.b.start_with?(PNG)
  end

  test "admin: slots are added, changed, moved and removed" do
    admin_sign_in
    note = board!("note", kind: "html", config: { "markdown" => "hi" })
    post "/admin/displays/#{@desk.id}/rotation", params: { op: "add", board: note.name, minutes: "2.5", from: "22:00", to: "07:00", days: %w[fri sat] }
    assert_redirected_to admin_display_path(@desk)
    assert_equal({ "board" => "note", "seconds" => 150, "when" => { "days" => %w[fri sat], "from" => "22:00", "to" => "07:00" } }, @desk.reload.rotation.last)

    post "/admin/displays/#{@desk.id}/rotation", params: { op: "up", index: 2, board: "note" }
    assert_equal %w[calendar note big-clock], rotation
    post "/admin/displays/#{@desk.id}/rotation", params: { op: "down", index: 0, board: "calendar" }
    assert_equal %w[note calendar big-clock], rotation

    post "/admin/displays/#{@desk.id}/rotation", params: { op: "change", index: 0, board: "note", minutes: "10", from: "", to: "" }
    assert_equal({ "board" => "note", "seconds" => 600 }, @desk.reload.rotation.first)

    post "/admin/displays/#{@desk.id}/rotation", params: { op: "remove", index: 0, board: "calendar" }
    assert_match(/changed since/, flash[:alert])
    assert_equal %w[note calendar big-clock], rotation

    post "/admin/displays/#{@desk.id}/rotation", params: { op: "remove", index: 1, board: "calendar" }
    assert_equal %w[note big-clock], rotation

    post "/admin/displays/#{@desk.id}/rotation", params: { op: "add", board: "secret", minutes: "5" }
    assert_match(/above desk-trmnl's realm/, flash[:alert])
  end

  test "admin: a board is shown now, taken down, and the rotation moved on" do
    admin_sign_in
    post "/admin/displays/#{@desk.id}/show", params: { board: "calendar", minutes: 30 }
    assert_redirected_to admin_display_path(@desk)
    shown = @desk.posts.live.sole
    assert_equal [ "calendar", "interrupt", "household" ], [ shown.board_name, shown.priority, shown.realm ]
    assert_in_delta 1800, shown.until - Time.current, 5

    get "/admin/displays/#{@desk.id}"
    assert_select "form[action=?]", admin_clear_display_post_path(@desk, shown), minimum: 1
    post "/admin/displays/#{@desk.id}/posts/#{shown.id}/clear"
    assert_equal 0, @desk.posts.live.count

    post "/admin/displays/#{@desk.id}/next"
    assert_match(/next board goes up/, flash[:notice])
  end

  test "admin: boards are listed, viewed on each screen, made, changed and deleted" do
    admin_sign_in
    get "/admin/displays/boards"
    assert_select "a[href=?]", admin_display_board_path("calendar")

    post "/admin/displays/boards", params: { name: "note", kind: "html", realm: "household", stale_after: 900, config: '{ "markdown": "# Bins" }' }
    assert_redirected_to admin_display_board_path("note")
    assert_equal [ "html", 900 ], DisplayBoard.find_by!(name: "note").then { |b| [ b.kind, b.stale_after ] }

    get "/admin/displays/boards/note"
    assert_select "img[src^=?]", admin_display_frame_path(@desk, board: "note")
    assert_select "textarea", /Bins/

    post "/admin/displays/boards", params: { name: "note", realm: "personal", config: "not json" }
    assert flash[:alert].present?
    post "/admin/displays/boards", params: { name: "note", realm: "personal", config: '{ "markdown": "# Glass" }' }
    assert_equal [ "personal", "# Glass" ], DisplayBoard.find_by!(name: "note").then { |b| [ b.realm, b.config["markdown"] ] }

    post "/admin/displays/boards/calendar/delete"
    assert_redirected_to admin_display_boards_path
    assert_equal %w[big-clock], rotation
  end

  test "a person sets the way a display hangs, its inks and its sleep, and its frames are drawn again" do
    fridge = display!("fridge", model: "trmnl_x")
    Displays::Render.ensure!(fridge, "clock")
    assert_equal [ 0, "grey16", %w[grey16 grey4 bw] ], Displays::Report.display(fridge, clearance: "personal").values_at(:rotate, :palette, :palettes)

    Displays.configure!(fridge, rotate: "90", palette: "grey4", max_sleep: 600)
    assert_equal [ 90, 702, 936, "grey4", 2, 600, 0 ], [ fridge.rotate, fridge.width, fridge.height, fridge.palette, fridge.depth, fridge.max_sleep, fridge.frames.count ]
    assert_equal [ 1872, 1404 ], fridge.panel_size
    perform_enqueued_jobs
    assert_equal [ 702, 936, 90, 2, 2, "png" ], @limner.last.values_at("width", "height", "rotate", "depth", "scale", "format")

    Displays.configure!(fridge, rotate: 270)
    assert_equal [ 270, 702, "grey4" ], [ fridge.rotate, fridge.width, fridge.palette ], "half a turn keeps the page, and what was not given stays"
    Displays::Render.ensure!(fridge, "clock")
    assert_no_difference -> { fridge.frames.count } do
      Displays.configure!(fridge, max_sleep: 120)
    end

    kitchen = display!("kitchen", model: "trmnl_og_bwry")
    Displays.configure!(kitchen, palette: "bw")
    assert_equal [ "bw", false, "png" ], [ kitchen.palette, kitchen.colour?, kitchen.frame_format ]
    desk = display!("desk-og")
    Displays.configure!(desk, palette: "grey4")
    assert_equal [ "grey4", "png" ], [ desk.palette, desk.frame_format ], "a TRMNL takes greys as a PNG"
    assert_match(/takes bw, grey4, not bwry/, assert_raises(Displays::Invalid) { Displays.configure!(desk, palette: "bwry") }.message)
    assert_raises(Displays::Invalid) { Displays.configure!(desk, rotate: 45) }
    assert_raises(Displays::Invalid) { Displays.configure!(desk, max_sleep: 5) }
  end

  test "a turned PNG frame is turned back upright for a person to look at" do
    grid = [ %w[00 01 10], %w[11 00 01] ]
    panel = Displays::Png.encode(grid.transpose.map(&:reverse), 2, type: 3, palette: "\x00\x00\x00\xFF\xFF\xFF\xFF\x00\x00\xFF\xFF\x00".b)
    upright = Displays::Png.upright(panel, rotate: 90)
    cells, depth, type, palette = Displays::Png.png_cells(upright)
    assert_equal [ grid, 2, 3, 12 ], [ cells, depth, type, palette.bytesize ]
    assert_equal panel, Displays::Png.upright(panel, rotate: 0)
  end

  test "the API and the admin page change a device's settings, and say what it may be set to" do
    patch "/v1/displays/#{@desk.id}", params: { rotate: 90, palette: "grey4", max_sleep: 600 }, headers: auth, as: :json
    assert_response :success
    assert_equal [ 90, 480, 800, "grey4", %w[bw grey4], 600 ], response.parsed_body.values_at("rotate", "width", "height", "palette", "palettes", "max_sleep")
    patch "/v1/displays/#{@desk.id}", params: { palette: "bwry" }, headers: auth, as: :json
    assert_response :unprocessable_entity
    patch "/v1/displays/#{@desk.id}", params: { audience: "On the desk." }, headers: auth, as: :json
    assert_equal [ "On the desk.", 90 ], response.parsed_body.values_at("audience", "rotate")

    admin_sign_in
    get "/admin/displays/#{@desk.id}"
    assert_select "form[action=?] select[name=palette] option[selected]", "/admin/displays/#{@desk.id}/settings", text: "4 greys"
    post "/admin/displays/#{@desk.id}/settings", params: { rotate: 0, palette: "bw", max_sleep_minutes: 2 }
    assert_redirected_to "/admin/displays/#{@desk.id}"
    assert_equal [ 0, 800, "bw", 120 ], @desk.reload.then { |d| [ d.rotate, d.width, d.palette, d.max_sleep ] }
  end
end
