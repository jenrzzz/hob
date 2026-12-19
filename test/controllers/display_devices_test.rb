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
    assert_equal frame.hex, body["filename"]
  end

  test "an adopted display gets its frame, how long to sleep, and is remembered as seen" do
    display = display!("desk-trmnl", realm: "personal", max_sleep: 300)
    frame = Displays::Render.ensure!(display, "clock")

    trmnl_display(display.token, "Battery-Voltage" => "4.12", "RSSI" => "-61", "FW-Version" => "1.6.2")
    assert_response :success
    assert_equal 0, body["status"]
    assert_equal frame.hex, body["filename"]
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

  test "an unknown or short token is not found" do
    get "/salver/nope/editions/latest.epub"
    assert_response :not_found
    trmnl_display("x" * 32)
    assert_response :not_found
  end
end
