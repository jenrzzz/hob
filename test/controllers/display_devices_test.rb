require "test_helper"

# The routes a display calls (DISPLAY.md, "Devices"): a TRMNL's BYOS API
# and a salver reader's editions. No bearer key: the token is the secret.
class DisplayDevicesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  MAC = "AA:BB:CC:DD:EE:FF".freeze

  setup { @limner = limner! }

  def trmnl_setup(mac = MAC)
    get "/api/setup", headers: { "ID" => mac }
  end

  def trmnl_display(token, **headers)
    get "/api/display", headers: { "ID" => MAC, "Access-Token" => token }.merge(headers)
  end

  test "setup makes a pending display, and each call while pending re-issues its token and its code" do
    trmnl_setup
    assert_response :success
    first = body
    assert_equal 200, first["status"]
    display = Display.find_by!(mac: MAC)
    assert display.pending?
    assert_equal [ first["api_key"], first["friendly_id"] ], [ display.token, display.friendly_id ]
    assert_match %r{/displays/#{display.token}/frames/blank\.bmp\z}, first["image_url"]

    trmnl_setup
    second = body
    assert_not_equal first["api_key"], second["api_key"]
    assert_not_equal first["friendly_id"], second["friendly_id"]
    trmnl_display(first["api_key"])
    assert_response :not_found
  end

  test "a device is the model its firmware says it is, with that panel's page, inks and format" do
    get "/api/setup", headers: { "ID" => MAC, "Model" => "x" }
    fridge = Display.find_by!(mac: MAC)
    assert_equal [ "trmnl_x", 936, 702, 4, 2, "grey16" ], [ fridge.model, fridge.width, fridge.height, fridge.depth, fridge.scale, fridge.palette ]
    assert_equal [ 1872, 1404 ], fridge.panel_size
    assert_match(/blank\.png\z/, body["image_url"])
    perform_enqueued_jobs
    assert_equal [ 936, 702, 2, 4, "png", 750_000 ], @limner.last.values_at("width", "height", "scale", "depth", "format", "max_bytes")
    assert_not @limner.last.key?("palette")
    get URI(body["image_url"]).path
    assert_equal "image/png", response.media_type

    # A display set up as an OG that turns out to have the four-colour panel.
    desk = display!("desk-trmnl")
    Displays::Render.ensure!(desk, "clock")
    get "/api/display", headers: { "ID" => desk.mac, "Access-Token" => desk.token, "Model" => "og_4clr" }
    assert_response :success
    assert_equal [ "trmnl_og_bwry", "bwry", 800, 0 ], [ desk.reload.model, desk.palette, desk.width, desk.frames.count ]
    perform_enqueued_jobs
    assert_equal [ "bwry", "png", 90_000 ], @limner.last.values_at("palette", "format", "max_bytes")
    assert_not @limner.last.key?("scale")
  end

  test "setup refuses an adopted device, so a MAC alone never gets its token" do
    trmnl_setup
    Displays.adopt!(friendly_id: body["friendly_id"], name: "desk-trmnl", owner: @principal, realm: "personal")
    trmnl_setup
    assert_response :not_found
    assert_match(/already set up/, body["message"])
  end

  test "setup wants a MAC" do
    trmnl_setup("not-a-mac")
    assert_response :bad_request
  end

  test "a pending display is shown its setup screen with the code on it" do
    trmnl_setup
    token, code = body.values_at("api_key", "friendly_id")
    perform_enqueued_jobs
    assert_includes @limner.last["source"]["html"], code

    trmnl_display(token)
    assert_response :success
    frame = Display.find_by!(mac: MAC).frames.find_by!(source: "setup")
    assert_equal frame.hex.first(31), body["filename"]
  end

  test "an adopted display gets its frame, how long to sleep, and is remembered as seen" do
    display = display!("desk-trmnl", realm: "personal", max_sleep: 300)
    frame = Displays::Render.ensure!(display, "clock")

    trmnl_display(display.token, "Battery-Voltage" => "4.12", "RSSI" => "-61", "FW-Version" => "1.6.2")
    assert_response :success
    assert_equal 0, body["status"]
    assert_equal frame.hex.first(31), body["filename"]
    assert_equal "http://www.example.com/displays/#{display.token}/frames/#{frame.hex}.bmp", body["image_url"]
    assert body["refresh_rate"].between?(Display::MIN_SLEEP, 300)
    assert_equal false, body["update_firmware"]
    display.reload
    assert_equal [ 4120, -61, "1.6.2" ], [ display.battery_mv, display.rssi, display.firmware ]
    assert display.last_seen_at > 1.minute.ago

    get body["image_url"]
    assert_response :success
    assert_equal "image/bmp", response.media_type
    assert_equal frame.bytes, response.body.b
  end

  test "a double-click moves the screen on to the next board, which gets its full time; a single press does not" do
    travel_to Time.zone.at(1_800_000_000 / 600 * 600 + 100) # 100 s into the first slot
    display = display!("desk-trmnl", max_sleep: 300)
    frames = %w[one two].map do |name|
      board = board!(name, kind: "html", config: { "html" => "<p>#{name}</p>" })
      Displays::Render.ensure!(display, "board:#{board.id}")
    end
    Displays.set_rotation!(display, [ { "board" => "one", "seconds" => 300 }, { "board" => "two", "seconds" => 300 } ])

    trmnl_display(display.token, "Update-Source" => "button")
    assert_equal [ frames[0].hex.first(31), 200 ], body.values_at("filename", "refresh_rate")
    assert_equal "guest_mode", body["special_function"], "what the firmware will run on a double-click"
    assert_not body.key?("action")

    # As Rack names the firmware's special_function header.
    trmnl_display(display.token, "HTTP_SPECIAL_FUNCTION" => "true")
    assert_equal [ frames[1].hex.first(31), 300, "guest_mode" ], body.values_at("filename", "refresh_rate", "action")

    travel 60
    trmnl_display(display.token)
    assert_equal [ frames[1].hex.first(31), 240 ], body.values_at("filename", "refresh_rate"), "it stays moved on"
    trmnl_display(display.token, "HTTP_SPECIAL_FUNCTION" => "true")
    assert_equal frames[0].hex.first(31), body["filename"], "and comes round again"
  end

  test "a revoked display is told to reset" do
    display = display!("desk-trmnl", status: "revoked")
    trmnl_display(display.token)
    assert_equal true, body["reset_firmware"]
  end

  test "a frame is only found under its own display's token" do
    mine = display!("desk-trmnl")
    other = display!("kitchen", realm: "household")
    frame = Displays::Render.ensure!(mine, "clock")
    get "/displays/#{other.token}/frames/#{frame.hex}.bmp"
    assert_response :not_found
    get "/displays/#{mine.token}/frames/blank.bmp"
    assert_equal "BM", response.body[0, 2]
  end

  test "the firmware's log is kept on the display" do
    display = display!("desk-trmnl")
    post "/api/log", params: { log: { logs_array: [ { message: "wifi weak" } ] } }.to_json,
                     headers: { "Access-Token" => display.token, "Content-Type" => "application/json" }
    assert_response :no_content
    assert_includes display.reload.log.last["entry"], "wifi weak"
  end

  test "a salver screen gets the post, then its frame, with when to come back and ETags" do
    pro = display!("dock", model: "xteink_x4pro", max_sleep: 300)
    frame = Displays::Render.ensure!(pro, "clock")

    get "/salver/#{pro.token}/editions/latest.epub"
    assert_response :success
    assert_equal "application/epub+zip", response.media_type
    assert response.headers["X-Salver-Next-Wake-In"].to_i.between?(60, 300)
    assert_in_delta Time.current.to_i, response.headers["X-Salver-Now"].to_i, 5
    assert_equal Time.current.in_time_zone(Displays.zone).to_date.iso8601, response.headers["X-Salver-Edition"]
    etag = response.headers["ETag"]

    get "/salver/#{pro.token}/editions/latest.epub", headers: { "If-None-Match" => etag }
    assert_response :not_modified

    get "/salver/#{pro.token}/editions/latest.bmp"
    assert_response :success
    assert_equal frame.bytes, response.body.b
    get "/salver/#{pro.token}/editions/latest.bmp", headers: { "If-None-Match" => %("#{frame.hex}") }
    assert_response :not_modified
  end

  test "a new reader post changes a reader's edition" do
    pocket = display!("pocket", model: "xteink_x3")
    get "/salver/#{pocket.token}/editions/latest.epub"
    etag = response.headers["ETag"]
    assert_equal "86400", response.headers["X-Salver-Next-Wake-In"]

    muse, _ = agent("muse")
    Displays.post!(displays: [ pocket ], author: muse, clearance: "household", role: "reader", title: "Read me",
                   content: { "markdown" => "words" })
    get "/salver/#{pocket.token}/editions/latest.epub", headers: { "If-None-Match" => etag }
    assert_response :success

    get "/salver/#{pocket.token}/editions/latest.bmp"
    assert_response :not_found # a reader alone has no frame

    get "/salver/#{pocket.token}/opds"
    assert_response :success
    assert_includes response.body, "/salver/#{pocket.token}/editions/latest.epub"
  end

  test "a screen's content opens in a browser as HTML, sealed, and the view is not a wake" do
    display = display!("desk-trmnl", max_sleep: 300)
    board!("note", kind: "html", config: { "html" => "<p>milk & <b>eggs</b></p><script>alert(1)</script>" })
    Displays.set_rotation!(display, [ { "board" => "note", "seconds" => 600 } ])
    sent = @limner.size

    get "/displays/#{display.token}/live"
    assert_response :success
    assert_equal "text/html", response.media_type
    policy = response.headers["Content-Security-Policy"]
    assert_includes policy, "default-src 'none'"
    assert_no_match(/script-src/, policy)
    assert_equal "no-store", response.headers["Cache-Control"]
    page = Nokogiri::HTML(response.body)
    frame = page.at_css("iframe")
    assert_equal "", frame["sandbox"], "the content gets no permission back"
    assert_equal [ "800", "480" ], [ frame["width"], frame["height"] ]
    assert_includes frame["srcdoc"], "<b>eggs</b>"
    assert_empty page.css("script"), "the agent's script is only text in srcdoc, never the page's"
    assert page.at_css("meta[http-equiv=refresh]")["content"].to_i.between?(Display::MIN_SLEEP, DisplayLiveController::REFRESH_MAX)
    assert_match(/desk-trmnl: note/, page.at_css("title").text)

    assert_equal sent, @limner.size, "an html board needs no limner"
    display.reload
    assert_nil display.last_seen_at
    assert_empty display.frames
  end

  test "a board limner draws from a URL shows its newest frame, and a pending display its setup code" do
    display = display!("desk-trmnl")
    board = board!("grafana-cpu", kind: "url", config: { "url" => "https://grafana.example/d/x" })
    Displays.set_rotation!(display, [ { "board" => board.name, "seconds" => 600 } ])

    get "/displays/#{display.token}/live"
    assert_includes Nokogiri::HTML(response.body).at_css("iframe")["srcdoc"], "not drawn yet"

    frame = Displays::Render.ensure!(display, "board:#{board.id}")
    get "/displays/#{display.token}/live"
    assert_includes Nokogiri::HTML(response.body).at_css("iframe")["srcdoc"], Base64.strict_encode64(frame.bytes)

    trmnl_setup
    get "/displays/#{body['api_key']}/live"
    assert_includes Nokogiri::HTML(response.body).at_css("iframe")["srcdoc"], Display.find_by!(mac: MAC).friendly_id
  end

  test "a browser opens any board the screen could show by name, links each, and nothing else by that token" do
    display = display!("desk-trmnl")
    board!("up-now", kind: "html", config: { "html" => "<p>first</p>" })
    board!("later", kind: "html", config: { "html" => "<p>second</p>" })
    board!("posted", kind: "html", config: { "html" => "<p>posted</p>" })
    board!("elsewhere", kind: "html", config: { "html" => "<p>not here</p>" })
    Displays.set_rotation!(display, [ { "board" => "up-now", "seconds" => 600 }, { "board" => "later", "seconds" => 600 } ])
    Displays.post!(displays: [ display ], author: @principal, clearance: "personal", role: "screen", title: "posted",
                   content: { "board" => "posted" }, priority: "rotate")

    get "/displays/#{display.token}/live/later"
    assert_response :success
    page = Nokogiri::HTML(response.body)
    assert_includes page.at_css("iframe")["srcdoc"], "second", "not what is up now"
    assert_match(/desk-trmnl: later/, page.at_css("title").text)
    assert_equal "later", page.at_css("nav b").text
    assert_equal [ "now", "up-now", "posted" ], page.css("nav a").map(&:text)
    assert_equal "/displays/#{display.token}/live/up-now", page.at_css("nav a[href$='up-now']")["href"]
    assert_equal DisplayLiveController::REFRESH_MAX, page.at_css("meta[http-equiv=refresh]")["content"].to_i

    get "/displays/#{display.token}/live/posted"
    assert_includes Nokogiri::HTML(response.body).at_css("iframe")["srcdoc"], "posted"

    get "/displays/#{display.token}/live"
    assert_equal "now", Nokogiri::HTML(response.body).at_css("nav b").text

    %w[elsewhere no-such-board].each do |name|
      get "/displays/#{display.token}/live/#{name}"
      assert_response :not_found, name
      assert_no_match(/not here/, response.body)
    end

    DisplayBoard.find_by!(name: "later").update!(realm: "intimate", config: { "html" => "<p>secret</p>" })
    get "/displays/#{display.token}/live/later"
    assert_response :not_found, "a board raised above the screen's realm stays in its rotation but is not shown"
    assert_no_match(/secret/, response.body)
    get "/displays/#{display.token}/live"
    assert_equal [ "up-now", "posted" ], Nokogiri::HTML(response.body).css("nav a").map(&:text)
    assert_empty display.reload.frames, "a view is not a wake"
  end

  test "a revoked display, a reader and a wrong token have no browser view" do
    get "/displays/#{display!('old', status: 'revoked').token}/live"
    assert_response :not_found
    get "/displays/#{display!('pocket', model: 'xteink_x3').token}/live"
    assert_response :not_found
    get "/displays/#{'x' * 32}/live"
    assert_response :not_found
  end

  test "an unknown or short token is not found" do
    get "/salver/nope/editions/latest.epub"
    assert_response :not_found
    trmnl_display("x" * 32)
    assert_response :not_found
  end
end
