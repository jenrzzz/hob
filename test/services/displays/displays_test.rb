require "test_helper"

# Displays (DISPLAY.md): what a screen shows, how long it sleeps, posts and
# the realms they may go to, and the frames limner draws.
class DisplaysTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @limner = limner!
    @desk = display!("desk-trmnl", realm: "personal")
    @muse, _ = agent("muse")
  end

  teardown { Todos::Backends::Fake.reset! }

  def post!(display = @desk, clearance: "household", role: "screen", priority: "interrupt", title: "Hello", ttl: nil)
    Displays.post!(displays: [ display ], author: @muse, clearance: clearance, role: role, title: title,
                   content: { "markdown" => "**hi**" }, priority: priority, ttl: ttl).first
  end

  test "a model fills in its panel, its roles and how long it may sleep" do
    x3 = display!("pocket", model: "xteink_x3")
    assert_equal [ "salver", 528, 792, %w[reader], 86_400 ], [ x3.kind, x3.width, x3.height, x3.roles, x3.max_sleep ]
    pro = display!("dock", model: "xteink_x4pro", max_sleep: 600)
    assert_equal [ %w[screen reader], 600 ], [ pro.roles, pro.max_sleep ]
  end

  test "an empty rotation shows the clock; a rotation shows its boards; a board above the display's realm is skipped" do
    assert_equal "clock", Displays.now(@desk).source

    calendar = board!("calendar")
    secret = board!("secret", realm: "intimate")
    @desk.update!(rotation: [ { "board" => "calendar", "seconds" => 300 }, { "board" => "secret", "seconds" => 300 } ])
    sources = (0...600).step(60).map { |s| Displays.now(@desk, at: Time.current + s).source }.uniq
    assert_equal [ "board:#{calendar.id}" ], sources
    assert_not_includes sources, "board:#{secret.id}"
  end

  test "setting a rotation refuses a board above the display's realm, or one that does not exist" do
    board!("secret", realm: "intimate")
    error = assert_raises(Displays::Forbidden) { Displays.set_rotation!(@desk, [ { "board" => "secret", "seconds" => 300 } ]) }
    assert_match(/above desk-trmnl's realm/, error.message)
    assert_raises(Displays::NotFound) { Displays.set_rotation!(@desk, [ { "board" => "nope", "seconds" => 300 } ]) }
  end

  test "the newest live interrupt post comes first, and the rotation comes back when it expires" do
    board!("calendar")
    @desk.update!(rotation: [ { "board" => "calendar", "seconds" => 300 } ])
    post!(title: "older")
    newest = post!(title: "newest", ttl: 600)

    showing = Displays.now(@desk)
    assert_equal [ newest.source, "newest" ], [ showing.source, showing.title ]
    assert_in_delta 600, showing.remaining, 2

    newest.clear!
    assert_equal "older", Displays.now(@desk).title
    assert_match(/\Aboard:/, Displays.now(@desk, at: Time.current + 3.hours).source)
  end

  test "a rotate post joins the rotation as a slot of its own" do
    board!("calendar")
    @desk.update!(rotation: [ { "board" => "calendar", "seconds" => 300 } ])
    post = post!(priority: "rotate")
    sources = (0...600).step(30).map { |s| Displays.now(@desk, at: Time.current + s).source }.uniq
    assert_includes sources, post.source
  end

  test "advancing draws the board after next, and leaves an interrupt post up and the rotation behind it alone" do
    boards = %w[one two three].map { |name| board!(name) }
    @desk.update!(rotation: boards.map { |b| { "board" => b.name, "seconds" => 300 } })
    freeze_time
    first = boards.index { |b| "board:#{b.id}" == Displays.now(@desk).source }
    after = "board:#{boards[(first + 2) % 3].id}"
    assert_enqueued_with(job: DisplayRenderJob, args: [ @desk.id, after ]) { Displays.advance!(@desk) }
    assert_equal "board:#{boards[(first + 1) % 3].id}", Displays.now(@desk.reload).source

    post = post!
    assert_no_changes(-> { @desk.reload.rotation_shift }) { Displays.advance!(@desk) }
    assert_equal post.source, Displays.now(@desk).source
  end

  test "advancing an empty rotation is nothing" do
    Displays.advance!(@desk)
    assert_equal [ 0, "clock" ], [ @desk.reload.rotation_shift, Displays.now(@desk).source ]
  end

  test "a pending display shows its setup screen" do
    pending = Display.create!(model: "trmnl_og", mac: "AA:BB:CC:DD:EE:01", friendly_id: "ABC234")
    assert_equal "setup", Displays.now(pending).source
  end

  test "a post is refused on a display below the poster's clearance, and on one without the role" do
    kitchen = display!("kitchen", realm: "household")
    error = assert_raises(Displays::Forbidden) { post!(kitchen, clearance: "personal") }
    assert_match(/household display and this request is at personal/, error.message)
    assert post!(kitchen, clearance: "household")

    assert_raises(Displays::Invalid) { post!(@desk, role: "reader") }
  end

  test "an author may post only so often" do
    Displays::POSTS_PER_HOUR.times { post! }
    error = assert_raises(Displays::Forbidden) { post! }
    assert_match(/limit is #{Displays::POSTS_PER_HOUR}/, error.message)
  end

  test "a screen post is drawn as soon as it is made" do
    assert_enqueued_with(job: DisplayRenderJob) { post! }
  end

  test "a wake serves the frame for now and sleeps until it changes, within the display's bounds" do
    calendar = board!("calendar")
    @desk.update!(rotation: [ { "board" => "calendar", "seconds" => 600 } ], max_sleep: 300)
    frame = Displays::Render.ensure!(@desk, "board:#{calendar.id}")

    wake = Displays.wake(@desk)
    assert_equal frame, wake.frame
    assert wake.sleep.between?(Display::MIN_SLEEP, 300)
    assert_equal wake.sleep, @desk.reload.last_sleep
  end

  test "a wake before anything is drawn gets the newest frame there is, asks for the right one, and comes back in a minute" do
    clock = Displays::Render.ensure!(@desk, "clock")
    post = post!
    clear_enqueued_jobs

    wake = nil
    assert_enqueued_with(job: DisplayRenderJob, args: [ @desk.id, post.source ]) { wake = Displays.wake(@desk) }
    assert_equal clock, wake.frame
    assert_equal Display::MIN_SLEEP, wake.sleep
  end

  test "a frame is drawn once, and again only when its source changes" do
    post = post!
    first = Displays::Render.ensure!(@desk, post.source)
    assert_equal 1, @limner.size
    assert_equal first, Displays::Render.ensure!(@desk, post.source)
    assert_equal 1, @limner.size

    travel 1.second do
      post.update!(content: { "markdown" => "changed" })
      Displays::Render.ensure!(@desk, post.source)
    end
    assert_equal 2, @limner.size
    sent = @limner.last
    assert_equal [ 800, 480, 0, 1, "bmp", "threshold" ], sent.values_at("width", "height", "rotate", "depth", "format", "mode")
    assert_includes sent["source"]["html"], "changed"
  end

  test "a view board reads its data no higher than the display's realm" do
    house = todo_backend("house", realm: "household")
    mine = todo_backend("mine", realm: "personal")
    Todos::Backends::Fake.store("house").todos["t1"] = { "id" => "t1", "title" => "Take the bins out", "status" => "open", "flagged" => true }
    Todos::Backends::Fake.store("mine").todos["t1"] = { "id" => "t1", "title" => "Call the doctor", "status" => "open", "flagged" => true }
    board = board!("todos", realm: "household", config: { "view" => "todos", "flagged" => true })
    kitchen = display!("kitchen", realm: "household")

    Clearance.with("intimate") { Displays::Render.ensure!(kitchen, "board:#{board.id}") }
    html = @limner.last["source"]["html"]
    assert_includes html, "Take the bins out"
    assert_not_includes html, "Call the doctor"
    assert house && mine
  end

  test "a url or Grafana board is photographed again when it goes stale, even when hob would send the same thing" do
    board = board!("fleet", kind: "grafana", config: { "dashboard" => "fleet", "panel" => 3 }, stale_after: 60)
    Displays::Render.ensure!(@desk, "board:#{board.id}")
    Displays::Render.ensure!(@desk, "board:#{board.id}")
    assert_equal 1, @limner.size
    Displays::Render.ensure!(@desk, "board:#{board.id}", now: 2.minutes.from_now)
    assert_equal 2, @limner.size
    assert_equal({ "grafana" => { "dashboard" => "fleet", "panel" => 3, "timezone" => Displays.zone.tzinfo.name } }, @limner.last["source"])
    assert_equal "dither", @limner.last["mode"]
  end

  test "a Grafana board waits for its panel to draw unless it says how long" do
    waits = board!("fleet", kind: "grafana", config: { "dashboard" => "fleet", "panel" => 3 })
    Displays::Render.ensure!(@desk, "board:#{waits.id}")
    assert_equal({ "ms" => 5000 }, @limner.last["wait"])

    quick = board!("quick", kind: "grafana", config: { "dashboard" => "fleet", "panel" => 4, "wait" => { "ms" => 1000 } })
    Displays::Render.ensure!(@desk, "board:#{quick.id}")
    assert_equal({ "ms" => 1000 }, @limner.last["wait"])

    clock = board!("clock")
    Displays::Render.ensure!(@desk, "board:#{clock.id}")
    assert_nil @limner.last["wait"]
  end

  test "the sweep draws what each screen shows now and next" do
    calendar = board!("calendar")
    todos = board!("todos-board", config: { "view" => "clock" })
    @desk.update!(rotation: [ { "board" => "calendar", "seconds" => 300 }, { "board" => "todos-board", "seconds" => 300 } ])
    Displays.sweep!
    assert_equal [ "board:#{calendar.id}", "board:#{todos.id}" ].sort, @desk.frames.pluck(:source).sort
  end

  test "limner failing is logged by the sweep, not raised" do
    @desk.update!(rotation: [])
    Displays::Limner.transport = ->(_) { [ 503, %({"error":"busy"}), {} ] }
    assert_nothing_raised { Displays.sweep! }
    assert_raises(Displays::Unavailable) { Displays::Render.ensure!(@desk, "clock") }
  end

  test "a reader's post is an EPUB a zip tool can read, mimetype first and stored" do
    reader = display!("pocket", model: "xteink_x3", realm: "personal")
    post!(reader, role: "reader", title: "On the tray")
    epub = Displays::Epub.build(reader, reader.posts.reader.live.to_a)
    assert epub.bytes.start_with?("PK\x03\x04".b)
    assert_equal "mimetype", epub.bytes[30, 8]
    assert_equal "application/epub+zip", epub.bytes[38, 20]

    Dir.mktmpdir do |dir|
      path = File.join(dir, "post.epub")
      File.binwrite(path, epub.bytes)
      listing = `unzip -l #{path} 2>&1`
      assert $?.success?, listing
      assert_match %r{OEBPS/post-1.xhtml}, listing
      chapter = `unzip -p #{path} OEBPS/post-1.xhtml`
      assert_includes chapter, "<strong>hi</strong>"
      assert_includes chapter, "On the tray"
      check = `unzip -t #{path} 2>&1`
      assert_match(/No errors detected/, check)
    end
  end

  test "a page sent to a reader keeps its readable part" do
    html = "<html><head><script>x()</script></head><body><nav>Menu</nav><article><h1 class='t'>Title</h1><p onclick='x'>Body <img src='a.png'><a href='/x'>link</a></p></article></body></html>"
    readable = Displays::Epub.readable(html)
    assert_equal %(<h1>Title</h1><p>Body <a href="/x">link</a></p>), readable.delete("\n")
  end

  test "a blank frame is a 1-bit BMP of the panel" do
    bmp = Displays::Bmp.blank(800, 480)
    assert_equal "BM", bmp[0, 2]
    assert_equal [ 800, 480, 1, 1 ], bmp[18, 12].unpack("l<l<vv")
    assert_equal 62 + 100 * 480, bmp.bytesize
  end

  test "the calendar board is the days as blocks, the month, or the list, and says no time of day" do
    travel_to Time.zone.parse("2026-12-30 21:50 UTC")
    events = [ { "start" => "2026-12-30T22:30:00Z", "end" => "2026-12-30T23:30:00Z", "title" => "Dentist", "location" => "450 Sutter" },
               { "all_day" => true, "start" => "2026-12-31", "end" => "2027-01-01", "title" => "New Year's Eve" } ]
    asked = []
    read = ->(filters = {}) { asked << filters; { "events" => events, "unavailable" => [] } }
    was = Calendars.method(:events)
    Calendars.define_singleton_method(:events, &read)
    begin
      draw = ->(config) { Displays::Pages.calendar(DisplayBoard.new(config: config), @desk, Time.current.in_time_zone(Displays.zone)) }
      days = draw.({})
      assert_includes days, %(class="dp-block)
      assert_includes days, "Dentist"
      assert_includes days, ">Next<"
      assert_no_match(/21:5\d/, days, "the minute it was drawn at is not on it")
      assert_includes draw.({ "style" => "month" }), "December 2026"
      assert_equal [ "2026-11-29", "2027-01-03" ], asked.last.values_at("from", "to")
      list = draw.({ "style" => "agenda" })
      assert_includes list, %(<ul class="items">)
      assert_not_includes list, %(class="dp-block)
    ensure
      Calendars.define_singleton_method(:events, was)
    end
  end

  test "a page is written in its panel's inks" do
    bwry = display!("kitchen", model: "trmnl_og_bwry")
    assert_includes Displays::Pages.clock(bwry), "--accent: #f00"
    assert_includes Displays::Pages.clock(@desk), "--accent: #000"
    assert_includes Displays::Pages.clock(display!("fridge", model: "trmnl_x")), "--u: 18.0px"
  end
end
