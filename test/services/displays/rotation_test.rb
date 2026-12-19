require "test_helper"

# Displays::Rotation (DISPLAY.md, "Boards and rotations"): where a screen's
# rotation is, as arithmetic on the clock.
class DisplaysRotationTest < ActiveSupport::TestCase
  setup { @zone = ENV["HOB_TIME_ZONE"]; ENV["HOB_TIME_ZONE"] = "America/Los_Angeles" }
  teardown { ENV["HOB_TIME_ZONE"] = @zone }

  def local(string)
    ActiveSupport::TimeZone["America/Los_Angeles"].parse(string)
  end

  ROTATION = [ { "board" => "calendar", "seconds" => 300 }, { "board" => "todos", "seconds" => 120 } ].freeze

  test "slots follow one another from the epoch, with the seconds left in each" do
    start = Time.zone.at((local("2026-12-21 10:00").to_i / 420) * 420) # a cycle boundary
    first = Displays::Rotation.at(ROTATION, start)
    assert_equal [ "calendar", 300 ], [ first.board, first.remaining ]

    later = Displays::Rotation.at(ROTATION, start + 299)
    assert_equal [ "calendar", 1 ], [ later.board, later.remaining ]

    second = Displays::Rotation.at(ROTATION, start + 300)
    assert_equal [ "todos", 120 ], [ second.board, second.remaining ]

    assert_equal "calendar", Displays::Rotation.at(ROTATION, start + 420).board
  end

  test "a slot outside its window is skipped, and an overnight window counts from the evening it opened" do
    rotation = [ { "board" => "calendar", "seconds" => 300, "when" => { "days" => %w[mon tue wed thu fri], "from" => "07:00", "to" => "09:30" } },
                 { "board" => "clock", "seconds" => 120, "when" => { "from" => "22:00", "to" => "07:00" } } ]

    assert_equal "calendar", Displays::Rotation.at(rotation, local("2026-12-21 08:00")).board # a Monday
    assert_nil Displays::Rotation.at(rotation, local("2026-12-19 08:00"))                     # a Saturday
    assert_nil Displays::Rotation.at(rotation, local("2026-12-21 12:00"))
    assert_equal "clock", Displays::Rotation.at(rotation, local("2026-12-21 23:30")).board
    assert_equal "clock", Displays::Rotation.at(rotation, local("2026-12-22 03:00")).board
  end

  test "an overnight window with days belongs to the day it opened" do
    rotation = [ { "board" => "clock", "seconds" => 120, "when" => { "days" => %w[fri], "from" => "22:00", "to" => "02:00" } } ]
    assert Displays::Rotation.open?(rotation.first, local("2026-12-18 23:00"))  # Friday night
    assert Displays::Rotation.open?(rotation.first, local("2026-12-19 01:00"))  # still Friday's night
    assert_not Displays::Rotation.open?(rotation.first, local("2026-12-20 01:00")) # Saturday's night
  end

  test "a slot's time left stops at the next window edge" do
    rotation = [ { "board" => "calendar", "seconds" => 3600 }, { "board" => "fleet", "seconds" => 600, "when" => { "from" => "09:00", "to" => "18:00" } } ]
    slot = Displays::Rotation.at(rotation, local("2026-12-21 08:58:30"))
    assert_equal "calendar", slot.board
    assert_equal 90, slot.remaining
  end

  test "errors name what is wrong with each slot" do
    assert_equal [], Displays::Rotation.errors(ROTATION)
    assert_equal [ "must be a list of slots" ], Displays::Rotation.errors({})
    problems = Displays::Rotation.errors([ { "board" => "", "seconds" => 5, "colour" => "red" },
                                           { "board" => "x", "seconds" => 60, "when" => { "days" => %w[someday], "from" => "7:00" } } ])
    assert_includes problems, "slot 1 has unknown keys colour"
    assert_includes problems, "slot 1 needs a board (a name)"
    assert_includes problems, "slot 1 seconds must be a whole number from 30 to 86400"
    assert_includes problems, "slot 2 when.days must be some of sun, mon, tue, wed, thu, fri, sat"
    assert_includes problems, "slot 2 when needs both from and to, or neither"
  end
end
