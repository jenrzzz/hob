require "test_helper"

# Widget boards (DISPLAY.md, "Widget boards"): what a config may say, where
# each widget goes, how pictures are drawn first, and agents' boards and
# rotation slots.
class DisplaysWidgetsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @limner = limner!
    @desk = display!("desk-trmnl", realm: "personal")
    @muse, _ = agent("muse", clearance: "personal")
  end

  teardown { Todos::Backends::Fake.reset! }

  CONFIG = { "title" => "Tuesday", "columns" => 2, "widgets" => [
    { "type" => "stat", "label" => "Inbox", "value" => "12", "unit" => "msgs" },
    { "type" => "list", "title" => "Pack", "items" => %w[passport charger] },
    { "type" => "text", "markdown" => "**Leave by 7**", "span" => 2 }
  ] }.freeze

  test "a config is checked widget by widget, with what each takes" do
    assert_equal [], Displays::Widgets.errors(CONFIG)
    problems = Displays::Widgets.errors({ "columns" => 5, "widgets" => [ { "type" => "stat", "value" => "1" }, { "type" => "gauge" },
                                                                         { "type" => "list", "items" => [], "colour" => "red" } ] })
    assert_includes problems, "columns is 1 to 4"
    assert_includes problems, "widget 1 needs a label"
    assert_includes problems, "widget 2 type must be one of text, stat, list, chart, progress, countdown, calendar, todos, clock, grafana, image"
    assert(problems.any? { |p| p.start_with?("widget 3 (list) has unknown keys colour") })
    assert_includes problems, "widget 3 needs items: 1 to 12 strings of at most 120 characters"
    assert_equal [ "widgets must be a list of 1 to 12" ], Displays::Widgets.errors({ "widgets" => [] })
  end

  test "widgets flow into rows, the last in a row widening to fill it, inside the panel" do
    geometry = Displays::Widgets.geometry(@desk, CONFIG)
    first, second, third = geometry.cells
    assert_equal first.y, second.y
    assert second.x > first.x
    assert third.y > first.y
    assert_equal third.x, first.x
    assert_equal second.x + second.w, third.x + third.w
    geometry.cells.each { |c| assert c.x + c.w <= 800 && c.y + c.h <= 480, "#{c.widget['type']} inside the panel" }

    alone = Displays::Widgets.geometry(@desk, { "columns" => 3, "widgets" => [ { "type" => "clock" } ] }).cells.first
    assert alone.w > 700, "a lone widget fills its row"
  end

  test "the new widgets say what they take" do
    assert_equal [], Displays::Widgets.errors({ "widgets" => [
      { "type" => "progress", "label" => "Budget", "value" => 412, "max" => 600, "unit" => "$" },
      { "type" => "countdown", "label" => "Denver", "date" => "2027-01-11" },
      { "type" => "calendar", "style" => "month", "tall" => 2 }, { "type" => "clock", "style" => "dial" } ] })
    problems = Displays::Widgets.errors({ "widgets" => [
      { "type" => "progress", "label" => "Budget", "value" => "lots", "max" => 0 }, { "type" => "countdown", "label" => "Denver", "date" => "soon" },
      { "type" => "calendar", "style" => "gantt", "tall" => 9 }, { "type" => "clock", "style" => "sundial" } ] })
    assert_equal [ "widget 1 needs a value, a number", "widget 1 max is a number above 0", "widget 2 needs a date (2027-01-15)",
                   "widget 3 tall is 1 to 3", "widget 3 style is one of timeline, agenda, month", "widget 4 style is one of about, dial, date, digital" ], problems
  end

  test "a countdown is whole days, and a progress bar is part full" do
    now = Time.zone.parse("2026-12-30 13:50")
    days = ->(date) { Displays::Widgets.countdown({ "date" => date }, now).values_at(:number, :unit) }
    assert_equal [ [ "12", "days" ], [ "Tomorrow", nil ], [ "Today", nil ], [ "3", "days ago" ] ],
                 [ days.("2027-01-11"), days.("2026-12-31"), days.("2026-12-30"), days.("2026-12-27") ]
    assert_in_delta 0.687, Displays::Widgets.fraction({ "value" => 412, "max" => 600 }), 0.001
    assert_equal 1.0, Displays::Widgets.fraction({ "value" => 140 })
  end

  test "a tall widget makes its row taller, and a large page takes a fourth column and smaller type" do
    config = { "columns" => 4, "widgets" => [ { "type" => "calendar", "tall" => 2 } ] + Array.new(5) { { "type" => "clock" } } }
    fridge = display!("fridge", model: "trmnl_x")
    geometry = Displays::Widgets.geometry(fridge, config)
    assert_equal 18.0, geometry.u
    top, bottom = geometry.cells.first, geometry.cells.last
    assert_equal 4, geometry.cells.count { |c| c.y == top.y }
    assert_in_delta 2.0, top.h / bottom.h.to_f, 0.05
    assert bottom.y + bottom.h <= 702
    assert_equal 3, Displays::Widgets.geometry(@desk, config).cells.count { |c| c.y == top.y || c.y == Displays::Widgets.geometry(@desk, config).cells.first.y }
  end

  test "a portrait screen takes at most two columns" do
    pro = display!("dock", model: "xteink_x4pro")
    cells = Displays::Widgets.geometry(pro, { "columns" => 3, "widgets" => Array.new(3) { { "type" => "clock" } } }).cells
    assert_equal 2, cells.map(&:y).uniq.size
  end

  test "a widget board is HTML with each widget's content, and live widgets read hob's data" do
    todo_backend("house", realm: "household")
    Todos::Backends::Fake.store("house").todos["t1"] = { "id" => "t1", "title" => "Take the bins out", "status" => "open", "flagged" => true }
    board = Displays.put_board!(name: "tuesday", author: @muse, clearance: "personal",
                                config: CONFIG.merge("widgets" => CONFIG["widgets"] + [ { "type" => "todos", "flagged" => true } ]))
    Displays::Render.ensure!(@desk, "board:#{board.id}")
    html = @limner.last["source"]["html"]
    assert_includes html, "Tuesday"
    assert_includes html, ">12<"
    assert_includes html, "passport"
    assert_includes html, "<strong>Leave by 7</strong>"
    assert_includes html, "Take the bins out"
    assert_includes html, ">Flagged<"
    assert_not_includes html, %(<span class="when"></span>)
    assert_equal "threshold", @limner.last["mode"]
  end

  test "a picture widget is drawn by limner at its cell's size first, and the board shows it with no network" do
    board = Displays.put_board!(name: "fleet", author: @muse, clearance: "personal", config: {
      "columns" => 2, "widgets" => [ { "type" => "grafana", "title" => "CPU", "dashboard" => "fleet", "panel" => 9 },
                                     { "type" => "stat", "label" => "Hosts", "value" => 4 } ] })
    assert board.volatile?
    Displays::Render.ensure!(@desk, "board:#{board.id}")
    picture, page = @limner.last(2)
    assert_equal({ "dashboard" => "fleet", "panel" => 9, "timezone" => Displays.zone.tzinfo.name }, picture["source"]["grafana"])
    assert_equal [ "png", "dither", 0, { "ms" => 5000 } ], picture.values_at("format", "mode", "rotate", "wait")
    cell = Displays::Widgets.geometry(@desk, board.config).cells.first
    assert_equal Displays::Widgets.picture_size(cell, Displays::Widgets.geometry(@desk, board.config).u), picture.values_at("width", "height")
    assert_match %r{<img src="data:image/png;base64,}, page["source"]["html"]
  end

  test "a picture limner cannot draw leaves its cell saying so, and the rest of the board is drawn" do
    board = Displays.put_board!(name: "fleet", author: @muse, clearance: "personal", config: {
      "widgets" => [ { "type" => "grafana", "dashboard" => "fleet", "panel" => 9 }, { "type" => "stat", "label" => "Hosts", "value" => 4 } ] })
    calls = []
    Displays::Limner.transport = lambda do |body|
      calls << body
      body["source"]["grafana"] ? [ 422, %({"error":"no such panel"}), {} ] : [ 200, Displays::Bmp.blank(800, 480), {} ]
    end
    Displays::Render.ensure!(@desk, "board:#{board.id}")
    assert_includes calls.last["source"]["html"], "Panel unavailable."
  end

  test "a board is its author's, stamped with the clearance it was made at, and someone else's name is refused" do
    board = Displays.put_board!(name: "tuesday", author: @muse, clearance: "household", config: CONFIG)
    assert_equal [ @muse, "household", "widgets" ], [ board.owner, board.realm, board.kind ]

    skipsy, _ = agent("skipsy", clearance: "personal")
    error = assert_raises(Displays::Forbidden) { Displays.put_board!(name: "tuesday", author: skipsy, clearance: "personal", config: CONFIG) }
    assert_match(/belongs to muse/, error.message)

    board!("calendar")
    assert_raises(Displays::Forbidden) { Displays.put_board!(name: "calendar", author: @muse, clearance: "personal", config: CONFIG) }
    assert_raises(Displays::Invalid) { Displays.put_board!(name: "bad", author: @muse, clearance: "personal", config: { "widgets" => [] }) }
  end

  test "an agent keeps only so many boards" do
    Displays::MAX_AGENT_BOARDS.times { |i| Displays.put_board!(name: "b#{i}", author: @muse, clearance: "household", config: CONFIG) }
    assert_raises(Displays::Forbidden) { Displays.put_board!(name: "one-more", author: @muse, clearance: "household", config: CONFIG) }
  end

  test "an agent's slot says who added it; it may change or remove its own, never a person's" do
    calendar = board!("calendar")
    Displays.set_rotation!(@desk, [ { "board" => "calendar", "seconds" => 300 } ])
    mine = Displays.put_board!(name: "tuesday", author: @muse, clearance: "personal", config: CONFIG)

    slot = Displays.add_slot!(@desk, mine, by: @muse, clearance: "personal", seconds: 120)
    assert_equal({ "board" => "tuesday", "seconds" => 120, "by" => "muse" }, slot)
    Displays.add_slot!(@desk, mine, by: @muse, clearance: "personal", seconds: 600, ends: 1.day.from_now.iso8601)
    assert_equal [ 300, 600 ], @desk.reload.rotation.map { |s| s["seconds"] }

    assert_raises(Displays::Forbidden) { Displays.add_slot!(@desk, calendar, by: @muse, clearance: "personal") }
    assert_raises(Displays::Forbidden) { Displays.remove_slot!(@desk, "calendar", by: @muse) }
    Displays.remove_slot!(@desk, "tuesday", by: @muse)
    assert_equal [ "calendar" ], @desk.reload.rotation.map { |s| s["board"] }
  end

  test "an agent changes no display below its clearance, and no board goes above a display's realm" do
    kitchen = display!("kitchen", realm: "household")
    personal_board = Displays.put_board!(name: "mine", author: @muse, clearance: "personal", config: CONFIG)
    error = assert_raises(Displays::Forbidden) { Displays.add_slot!(kitchen, personal_board, by: @muse, clearance: "personal") }
    assert_match(/only displays it may post to/, error.message)

    house, _ = agent("house", clearance: "household")
    assert_raises(Displays::Forbidden) { Displays.add_slot!(kitchen, personal_board, by: house, clearance: "household") }
  end

  test "a slot drops out when its until passes" do
    board = Displays.put_board!(name: "tuesday", author: @muse, clearance: "personal", config: CONFIG)
    Displays.add_slot!(@desk, board, by: @muse, clearance: "personal", ends: 10.minutes.from_now.iso8601)
    assert_equal "board:#{board.id}", Displays.now(@desk).source
    assert Displays.now(@desk).remaining <= 600
    assert_equal "clock", Displays.now(@desk, at: 11.minutes.from_now).source
  end

  test "deleting a board takes it out of every rotation" do
    board = Displays.put_board!(name: "tuesday", author: @muse, clearance: "personal", config: CONFIG)
    Displays.add_slot!(@desk, board, by: @muse, clearance: "personal")
    assert_equal [ "desk-trmnl" ], Displays.rotations_with(board)
    Displays.delete_board!(board, by: @muse)
    assert_equal [], @desk.reload.rotation
    assert_nil DisplayBoard.find_by(name: "tuesday")
  end
end
