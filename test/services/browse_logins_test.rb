require "test_helper"

# Browse::Logins (BROWSE.md, "Logins"): gofer judges each login and says
# which changed; hob tells the owner once, with a push and a todo, and says
# once when a browser stops answering.
class BrowseLoginsTest < ActiveSupport::TestCase
  Gofer = Browse::Backends::Gofer

  def login(name, status, changed:, previous: "signed_in", detail: "the page sent us to /auth/enter-email")
    { "name" => name, "url" => "https://myaccount.#{name}.com/seg/", "status" => status, "since" => "2026-12-15T12:20:04Z",
      "previous" => previous, "checked_at" => "2026-12-15T12:20:04Z", "detail" => detail, "error" => nil, "changed" => changed }
  end

  setup do
    ENV["HOB_TEST_GOFER_KEY"] = "gofer-secret"
    @mini = browser("mini-chrome", kind: "gofer", config: { "url" => "http://mini.test:8378", "key_env" => "HOB_TEST_GOFER_KEY" })
    @house = todo_backend("jenner-todos", realm: "personal", primary: true)
    @calls = []
    @answer = [ 200, { "logins" => [] }.to_json ]
    Gofer.transport = lambda do |verb, url, body, _headers|
      @calls << [ verb, url, body && JSON.parse(body) ]
      @answer.is_a?(Proc) ? @answer.call : @answer
    end
    @pings = []
    Notify.transport = ->(url, title, body, _h) { @pings << [ title, body ]; "200" }
    ENV["HOB_NOTIFY_URL"] = "https://ntfy.test/house"
    Browse::Logins.cache = ActiveSupport::Cache::MemoryStore.new
  end

  teardown do
    Gofer.transport = nil
    Notify.transport = nil
    Browse::Logins.cache = nil
    Todos::Backends::Fake.reset!
    ENV.delete("HOB_TEST_GOFER_KEY")
    ENV.delete("HOB_NOTIFY_URL")
  end

  def todos
    Todos::Backends::Fake.store("jenner-todos").todos.values
  end

  test "a login newly signed out is a push and a todo for the owner; the same news again is neither" do
    @answer = [ 200, { "logins" => [ login("nytimes", "signed_out", changed: true), login("newyorker", "signed_in", changed: false, previous: nil) ] }.to_json ]
    outcome = Browse::Logins.check!(@mini)

    assert_equal [ "POST", "http://mini.test:8378/v1/logins/check", {} ], @calls.last
    assert_equal %w[nytimes newyorker], outcome["logins"].map { |l| l["name"] }
    assert_equal 1, @pings.size
    title, body = @pings.first
    assert_equal "mini-chrome: signed out of myaccount.nytimes.com", title
    assert_includes body, "the page sent us to /auth/enter-email"
    assert_includes body, "bin/gofer open myaccount.nytimes.com"
    assert_includes body, "on mini.test"
    assert_equal [ "Sign mini-chrome back into myaccount.nytimes.com" ], todos.map { |t| t["title"] }

    @answer = [ 200, { "logins" => [ login("nytimes", "signed_out", changed: false) ] }.to_json ]
    Browse::Logins.check!(@mini)
    assert_equal 1, @pings.size
    assert_equal 1, todos.size
  end

  test "signed back in, or signed out at the first check, is said only for signed out" do
    @answer = [ 200, { "logins" => [ login("nytimes", "signed_in", changed: true, previous: "signed_out"),
                                      login("wsj", "signed_out", changed: true, previous: nil) ] }.to_json ]
    Browse::Logins.check!(@mini)
    assert_equal [ "mini-chrome: signed out of myaccount.wsj.com" ], @pings.map(&:first)
  end

  test "a browser that stops answering is said once per outage, and again after it has answered" do
    @answer = -> { raise Errno::ECONNREFUSED }
    2.times { assert_match(/unreachable/, Browse::Logins.check!(@mini)["error"]) }
    assert_equal [ "mini-chrome: not answering" ], @pings.map(&:first)
    assert_includes @pings.first[1], "hob:browse:check[mini-chrome]"

    @answer = [ 200, { "logins" => [] }.to_json ]
    Browse::Logins.check!(@mini)
    @answer = [ 401, { "error" => "unauthorized" }.to_json ]
    Browse::Logins.check!(@mini)
    assert_equal 2, @pings.size
    assert_includes @pings.last[1], "refused mini-chrome's key"
    assert_empty todos
  end

  test "a gofer from before logins is skipped quietly" do
    @answer = [ 404, { "error" => "not found" }.to_json ]
    outcome = Browse::Logins.check!(@mini)
    assert_equal [], outcome["logins"]
    assert_empty @pings
  end

  test "no todo backend: the push still goes" do
    @house.update!(enabled: false)
    @answer = [ 200, { "logins" => [ login("nytimes", "signed_out", changed: true) ] }.to_json ]
    Browse::Logins.check!(@mini)
    assert_equal 1, @pings.size
  end

  test "the job sweeps every enabled browser; one without logins answers none" do
    browser("other", kind: "fake")
    browser("off", kind: "gofer", enabled: false, config: { "url" => "http://off.test:8378", "key_env" => "HOB_TEST_GOFER_KEY" })
    BrowseLoginsJob.perform_now
    assert_equal [ "http://mini.test:8378/v1/logins/check" ], @calls.map(&:second)
  end
end
