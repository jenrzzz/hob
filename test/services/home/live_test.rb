require "test_helper"

# Home::Live (HOME.md, "Fast"): a home's calendar and todos are handed over
# from the last answer and asked for again behind the page.
class Home::LiveTest < ActiveSupport::TestCase
  WIDGET = { "type" => "todos", "flagged" => true }.freeze

  setup do
    @asked = []
    Home::Live.inline = false
    Home::Live.store = ActiveSupport::Cache::MemoryStore.new
    Home::Live.runner = ->(&work) { @asked << work }
    todo_backend("house", realm: "household")
    todo_backend("mine", realm: "intimate")
    todo!("house", "t1", "Take the bins out")
    todo!("mine", "t1", "Call the doctor")
  end

  teardown do
    Home::Live.inline = Home::Live.store = Home::Live.runner = nil
    Todos::Backends::Fake.reset!
  end

  def todo!(backend, id, title)
    Todos::Backends::Fake.store(backend).todos[id] = { "id" => id, "title" => title, "status" => "open", "flagged" => true }
  end

  def read(realm = "household", now: Time.current)
    Clearance.with(realm) { Home::Live.read(WIDGET, now.in_time_zone(Displays.zone)) }
  end

  def titles(data)
    data[:todos].map { |todo| todo[:title] }
  end

  def answer!
    @asked.shift.call while @asked.any?
  end

  test "the first read does not wait: it says it is reading, and one asking goes out" do
    assert_equal({ pending: true }, read)
    assert_equal({ pending: true }, read)
    assert_equal 1, @asked.size
    answer!
    assert_equal [ "Take the bins out" ], titles(read)
    assert_empty @asked
  end

  test "an old answer is handed over while the backend is asked again" do
    read
    answer!
    todo!("house", "t2", "Water the plants")
    travel_to(Time.current + Home::Live::FRESH + 1) do
      assert_equal [ "Take the bins out" ], titles(read)
      assert_equal 1, @asked.size
      answer!
      assert_equal [ "Take the bins out", "Water the plants" ], titles(read).sort
    end
  end

  test "an answer read at one clearance is not handed to another" do
    read("intimate")
    answer!
    assert_equal [ "Call the doctor", "Take the bins out" ], titles(read("intimate")).sort
    assert_equal({ pending: true }, read("household"))
    answer!
    assert_equal [ "Take the bins out" ], titles(read("household"))
  end

  test "a todo ticked off leaves the kept answer at once, and an asking already out does not bring it back" do
    read
    answer!
    travel_to(Time.current + Home::Live::FRESH + 1) do
      read
      Home::Live.completed("house:t1")
      assert_empty titles(read)
      answer! # read the list before the todo was done
      assert_empty titles(read)
    end
  end

  test "a backend that cannot answer leaves the last answer, or says so when there is none" do
    list = Todos.method(:list)
    Todos.define_singleton_method(:list) { |*| raise Todos::Unavailable, "down" }
    read
    answer!
    assert_equal({ failed: true }, read)
    Todos.define_singleton_method(:list, list)
    answer!
    assert_equal [ "Take the bins out" ], titles(read)
  ensure
    Todos.define_singleton_method(:list, list)
  end
end
