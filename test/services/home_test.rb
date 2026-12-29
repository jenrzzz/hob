require "test_helper"

# Home (HOME.md): a browser display's page. What its panels are, in what
# order, and what of hob they may read.
class HomeTest < ActiveSupport::TestCase
  setup do
    @home = Displays.register_browser!(name: "desk-home", owner: @principal, realm: "personal")
    @muse, _ = agent("muse")
  end

  teardown do
    Todos::Backends::Fake.reset!
    ENV.delete("HOB_GRAFANA_URL")
    ENV.delete("HOB_HOME_FRAMES")
  end

  def layout!(*slots)
    Displays.set_rotation!(@home, slots.map { |slot| { "seconds" => 300 }.merge(slot.is_a?(String) ? { "board" => slot } : slot) })
  end

  def post!(content, title: "Hello", priority: "interrupt", clearance: "household")
    Displays.post!(displays: [ @home ], author: @muse, clearance: clearance, role: "screen", title: title, content: content, priority: priority).first
  end

  test "a home is a browser display: a screen nothing sweeps, that agents post to like any other" do
    assert_equal [ "browser", %w[screen], true ], [ @home.kind, @home.roles, @home.browser? ]
    assert_equal @home, Home.default_for(@principal)
    limner = limner!
    Displays.sweep!
    assert_empty limner
    assert_predicate post!({ "markdown" => "hi" }), :persisted?
  end

  test "every open slot shows at once, in order, each as wide as its span says" do
    board!("clock")
    board!("numbers", kind: "widgets", config: { "title" => "Numbers", "columns" => 2, "widgets" => [
      { "type" => "stat", "label" => "Inbox", "value" => 12 }, { "type" => "text", "markdown" => "**bold**" } ] })
    board!("later", config: { "view" => "clock" })
    layout!("clock", { "board" => "numbers", "span" => 3 }, { "board" => "later", "until" => 1.hour.ago.iso8601 })

    panels = Home.panels(@home)
    assert_equal %w[board:clock board:numbers], panels.map(&:key)
    assert_equal [ 1, 3 ], panels.map(&:span)
    assert_equal "Numbers", panels.last.title
    assert_equal %w[stat text], panels.last.locals[:cells].map { |c| c[:type] }

    layout!("numbers")
    assert_equal 2, Home.panels(@home).first.span, "a widget board is as wide as its own columns unless its slot says"
  end

  test "interrupt posts come first, newest on top; a rotate post joins the end; a board above the home's realm is left out" do
    board!("clock")
    board!("secret", realm: "intimate")
    @home.update_columns(rotation: [ { "board" => "secret", "seconds" => 300 }, { "board" => "clock", "seconds" => 300 } ])
    joined = post!({ "markdown" => "later" }, priority: "rotate")
    older = post!({ "markdown" => "one" })
    older.update_columns(created_at: 1.minute.ago)
    newest = post!({ "markdown" => "two" })

    panels = Home.panels(@home)
    assert_equal [ "post:#{newest.id}", "post:#{older.id}", "board:clock", "post:#{joined.id}" ], panels.map(&:key)
    assert_equal [ true, true, nil, false ], panels.map(&:emphasis)
    assert_equal "muse", panels.first.by

    newest.clear!
    assert_not_includes Home.panels(@home).map(&:key), "post:#{newest.id}"
  end

  test "markdown is scrubbed into the page, and HTML goes to a sealed frame instead" do
    said = post!({ "markdown" => "**hi** <script>alert(1)</script><img src=x onerror=alert(2)>" })
    html = post!({ "html" => "<b onclick=x>raw</b><script>go()</script>" })
    panels = Home.panels(@home).index_by(&:key)

    prose = panels["post:#{said.id}"]
    assert_equal "prose", prose.partial
    assert_includes prose.locals[:html], "<strong>hi</strong>"
    assert_no_match(/<script|<img/, prose.locals[:html])

    frame = panels["post:#{html.id}"]
    assert_equal [ "frame", true ], [ frame.partial, frame.locals[:sealed] ]
    assert_match %r{\A/home/desk-home/sealed/post:#{html.id}\?v=\d+\z}, frame.locals[:src]
    assert_includes Home.sealed(@home, "post:#{html.id}"), "<script>go()</script>"
    assert_nil Home.sealed(@home, "post:#{said.id}")
  end

  test "a sealed board is served only while the home shows it" do
    board!("page", kind: "html", config: { "html" => "<p>made by hand</p>" })
    assert_nil Home.sealed(@home, "board:page")
    layout!("page")
    assert_includes Home.sealed(@home, "board:page"), "made by hand"
    assert_nil Home.sealed(@home, "board:nope")
  end

  test "todos are read at the home's realm, whoever is looking" do
    todo_backend("house", realm: "household")
    todo_backend("mine", realm: "intimate")
    Todos::Backends::Fake.store("house").todos["t1"] = { "id" => "t1", "title" => "Take the bins out", "status" => "open", "flagged" => true }
    Todos::Backends::Fake.store("mine").todos["t1"] = { "id" => "t1", "title" => "Call the doctor", "status" => "open", "flagged" => true }
    board!("flagged", config: { "view" => "todos", "flagged" => true })
    layout!("flagged")

    todos = Home.panels(@home).first.locals[:cells].first[:data][:todos]
    assert_equal [ [ "house:t1", "Take the bins out" ] ], todos.map { |t| [ t[:id], t[:title] ] }
  end

  test "a view only a browser shows is refused on any other display" do
    board!("waiting", config: { "view" => "waiting" })
    layout!("waiting")
    assert_equal "Waiting on you", Home.panels(@home).first.title

    desk = display!("desk-trmnl")
    error = assert_raises(Displays::Invalid) { Displays.set_rotation!(desk, [ { "board" => "waiting", "seconds" => 300 } ]) }
    assert_match(/only a browser display/, error.message)
    assert_raises(Displays::Invalid) { Displays.add_slot!(desk, DisplayBoard.find_by!(name: "waiting"), by: @principal, clearance: "household") }
  end

  test "a grafana board is a live panel from the person's own Grafana, once hob knows where it is" do
    board!("cpu", kind: "grafana", config: { "dashboard" => "cadance", "panel" => 4, "vars" => { "host" => "cadance" }, "height" => 300 })
    layout!("cpu")
    assert_equal "notice", Home.panels(@home).first.partial

    ENV["HOB_GRAFANA_URL"] = "https://grafana.example/"
    panel = Home.panels(@home).first
    assert_equal [ "frame", 2, 300 ], [ panel.partial, panel.span, panel.locals[:height] ]
    assert_equal "https://grafana.example/d-solo/cadance/_?orgId=1&panelId=4&var-host=cadance&from=now-6h&to=now&refresh=1m&kiosk", panel.locals[:src]
    assert_equal %w[grafana.example], Home.frame_hosts
  end

  test "a url board is framed only from a host the home may frame" do
    board!("briefing", kind: "url", config: { "url" => "https://curator.example/briefing" })
    layout!("briefing")
    assert_equal "notice", Home.panels(@home).first.partial

    ENV["HOB_HOME_FRAMES"] = "curator.example, other.example"
    panel = Home.panels(@home).first
    assert_equal [ "frame", "https://curator.example/briefing" ], [ panel.partial, panel.locals[:src] ]
  end

  test "a board that cannot be read leaves a notice, and the rest of the page stands" do
    board!("due", config: { "view" => "todos" })
    board!("clock")
    layout!("due", "clock")
    list = Todos.method(:list)
    Todos.define_singleton_method(:list) { |*| raise Todos::Unavailable, "down" }
    assert_equal %w[notice widgets], Home.panels(@home).map(&:partial)
  ensure
    Todos.define_singleton_method(:list, list)
  end

  test "a slot's span is 1 to 4" do
    assert_match(/span is 1 to 4/, Displays::Rotation.errors([ { "board" => "a", "seconds" => 300, "span" => 5 } ]).join)
    assert_empty Displays::Rotation.errors([ { "board" => "a", "seconds" => 300, "span" => 4 } ])
  end
end
