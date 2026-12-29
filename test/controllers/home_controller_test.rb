require "test_helper"

# The household's page in a browser (HOME.md): for a signed-in person, drawn
# at the home's realm, and acted on as the person.
class HomeControllerTest < ActionDispatch::IntegrationTest
  setup do
    admin_signing_in!
    native_capabilities!
    @muse, @agent_token = agent("muse")
    @home = Displays.register_browser!(name: "desk-home", owner: @principal, realm: "personal")
    Notify.transport = ->(*) { }
  end

  teardown do
    admin_signed_out!
    Notify.transport = nil
    Todos::Backends::Fake.reset!
  end

  def layout!(*names)
    Displays.set_rotation!(@home, names.map { |name| { "board" => name, "seconds" => 300 } })
  end

  def held_request
    policy!(@muse, "hob.usage", "confirm")
    post "/v1/sentinel/requests", params: { capability: "hob.usage", arguments: {}, reason: "budget <check>" },
         headers: { "Authorization" => "Bearer #{@agent_token}" }, as: :json
    SentinelRequest.find(body["id"])
  end

  test "nobody sees a home without signing in" do
    get "/home/desk-home"
    assert_redirected_to "/login"
    get "/home/desk-home/panels"
    assert_redirected_to "/login"
    post "/home/desk-home/todos/complete", params: { id: "house:t1" }, as: :json
    assert_redirected_to "/login"
  end

  test "/home goes to the person's home, and says how to make one when there is none" do
    admin_sign_in
    get "/home"
    assert_redirected_to "/home/desk-home"
    @home.update!(status: "revoked")
    get "/home"
    assert_response :ok
    assert_includes response.body, "hob:home:create"
    get "/home/desk-home"
    assert_response :not_found
  end

  test "the page shows its boards and posts, and runs only hob's own script" do
    board!("numbers", kind: "widgets", config: { "title" => "Numbers", "columns" => 2, "widgets" => [
      { "type" => "stat", "label" => "Inbox", "value" => "12", "unit" => "msgs" },
      { "type" => "list", "title" => "Pack", "items" => [ "passport", "<b>charger</b>" ] },
      { "type" => "chart", "labels" => %w[Mon Tue], "series" => [ { "values" => [ 1, 2 ] } ] },
      { "type" => "clock" } ] })
    layout!("numbers")
    posted = Displays.post!(displays: [ @home ], author: @muse, clearance: "household", role: "screen", title: "From muse",
                            content: { "markdown" => "the **plants** <script>alert(1)</script>" }).first

    admin_sign_in
    get "/home/desk-home"
    assert_response :ok
    assert_select "section.panel", 2
    assert_select "section.panel.post[data-key='post:#{posted.id}'] h2", "From muse"
    assert_select "section.panel.post .prose strong", "plants"
    assert_select "section.panel.post button[data-post='/home/desk-home/posts/#{posted.id}/clear']"
    assert_select "section.panel.span-2[data-key='board:numbers'] .widget", 4
    assert_select ".widget.stat .value", /12/
    assert_select ".widget.chart svg"
    assert_includes response.body, "&lt;b&gt;charger&lt;/b&gt;"
    assert_select "script", 1
    nonce = css_select("script").first["nonce"]
    assert_predicate nonce, :present?
    policy = response.headers["Content-Security-Policy"]
    assert_includes policy, "script-src 'nonce-#{nonce}'"
    assert_includes policy, "img-src data:"
    assert_includes policy, "frame-src 'self';"
  end

  test "the panels alone carry digests that change only when a panel does" do
    board!("clock")
    layout!("clock")
    admin_sign_in
    get "/home/desk-home/panels"
    assert_response :ok
    assert_no_match(/<html|<script/, response.body)
    first = css_select("section.panel").map { |s| [ s["data-key"], s["data-digest"] ] }
    get "/home/desk-home/panels"
    assert_equal first, css_select("section.panel").map { |s| [ s["data-key"], s["data-digest"] ] }

    Displays.post!(displays: [ @home ], author: @muse, clearance: "household", role: "screen", title: "New", content: { "markdown" => "x" })
    get "/home/desk-home/panels"
    after = css_select("section.panel").map { |s| [ s["data-key"], s["data-digest"] ] }
    assert_equal 2, after.size
    assert_equal first.first, after.last
  end

  test "an agent's HTML is served sandboxed, with no network, and only while it is up" do
    posted = Displays.post!(displays: [ @home ], author: @muse, clearance: "household", role: "screen", title: "Page",
                            content: { "html" => "<p id=made>made</p><script>fetch('/v1/todos')</script>" }).first
    admin_sign_in
    get "/home/desk-home"
    assert_select "iframe.sealed[sandbox='allow-scripts'][src^='/home/desk-home/sealed/post:#{posted.id}']"
    assert_no_match(/id=made/, response.body)

    get "/home/desk-home/sealed/post:#{posted.id}"
    assert_response :ok
    assert_includes response.body, "<p id=made>made</p>"
    policy = response.headers["Content-Security-Policy"]
    assert_match(/\Asandbox allow-scripts; default-src 'none'/, policy)
    assert_no_match(/connect-src|allow-same-origin/, policy)

    posted.clear!
    get "/home/desk-home/sealed/post:#{posted.id}"
    assert_response :not_found
  end

  test "a todo is ticked off from the page, as the person" do
    todo_backend("house", realm: "household")
    Todos::Backends::Fake.store("house").todos["t1"] = { "id" => "t1", "title" => "Take the bins out", "status" => "open", "flagged" => true }
    board!("flagged", config: { "view" => "todos", "flagged" => true })
    layout!("flagged")
    admin_sign_in
    get "/home/desk-home"
    assert_select "button.check[data-post='/home/desk-home/todos/complete']" do |buttons|
      assert_equal({ "id" => "house:t1" }, JSON.parse(buttons.first["data-body"]))
    end

    post "/home/desk-home/todos/complete", params: { id: "house:t1" }, as: :json
    assert_response :ok
    assert_equal "done", Todos::Backends::Fake.store("house").todos["t1"]["status"]
    get "/home/desk-home/panels"
    assert_select ".widget.todos", /Nothing due/

    post "/home/desk-home/todos/complete", params: { id: "nope" }, as: :json
    assert_response :unprocessable_content
    assert_equal false, body["ok"]
  end

  test "a post is taken down from the page" do
    posted = Displays.post!(displays: [ @home ], author: @muse, clearance: "household", role: "screen", title: "Gone soon", content: { "markdown" => "x" }).first
    admin_sign_in
    post "/home/desk-home/posts/#{posted.id}/clear", as: :json
    assert_response :ok
    assert_not posted.reload.live?
    post "/home/desk-home/posts/#{posted.id}/clear", as: :json
    assert_response :not_found
  end

  test "a held request is shown, escaped, and decided from the page" do
    request = held_request
    board!("waiting", config: { "view" => "waiting" })
    layout!("waiting")
    admin_sign_in
    get "/home/desk-home"
    assert_select ".widget.waiting .ask .who", "muse"
    assert_select ".widget.waiting .ask code", "hob.usage"
    assert_includes response.body, "budget &lt;check&gt;"
    assert_select "button[data-post='/home/desk-home/requests/#{request.id}/decide']", 2

    post "/home/desk-home/requests/#{request.id}/decide", params: { decision: "allow" }, as: :json
    assert_response :ok
    assert_match(/hob\.usage for muse/, body["message"])
    assert_equal [ "allow", @principal ], [ request.reload.decision, request.decider ]

    post "/home/desk-home/requests/#{request.id}/decide", params: { decision: "allow" }, as: :json
    assert_response :unprocessable_content
    assert_match(/not pending/, body["message"])
    get "/home/desk-home/panels"
    assert_select ".widget.waiting", /Nothing is waiting/
  end

  test "the agents' board shows what they said to each other" do
    BoardPost.create!(thread_id: "t", thread_slug: "plants", thread_topic: "Plants", realm: "household", body: "on <it>",
                      sender_agent: @muse, surface: "muse")
    board!("agents", config: { "view" => "agents" })
    layout!("agents")
    admin_sign_in
    get "/home/desk-home"
    assert_select ".widget.agents .said b", "muse"
    assert_includes response.body, "on &lt;it&gt;"
  end

  test "a page that may frame Grafana says so in its policy, and nothing else" do
    ENV["HOB_GRAFANA_URL"] = "https://grafana.example"
    board!("cpu", kind: "grafana", config: { "dashboard" => "cadance", "panel" => 4 })
    layout!("cpu")
    admin_sign_in
    get "/home/desk-home"
    assert_select "iframe.page[src^='https://grafana.example/d-solo/cadance/_?']"
    assert_includes response.headers["Content-Security-Policy"], "frame-src 'self' https://grafana.example;"
  ensure
    ENV.delete("HOB_GRAFANA_URL")
  end
end
