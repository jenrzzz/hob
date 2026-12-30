require "test_helper"

# The clock and the calendar as an e-ink frame draws them (DISPLAY.md, "The
# clock", "The calendar"): the time to the quarter hour, and the days as
# blocks.
class DisplaysCalendarTest < ActiveSupport::TestCase
  def at(text) = Time.find_zone("America/Los_Angeles").parse("2026-12-30 #{text}")

  def event(from, to, title, ended: false, day: 0)
    { start: at(from) + day.days, end: to && at(to) + day.days, title: title, when: from, all_day: false, ended: ended }
  end

  test "the time is told to the quarter hour, so a frame is right for as long as it is up" do
    words = ->(time) { Displays::Clockface.about(at(time)).words }
    assert_equal [ "quarter to two", "quarter to two", "two o’clock", "quarter past two", "half past two" ],
                 [ words.("13:38"), words.("13:52"), words.("13:53"), words.("14:10"), words.("14:35") ]
    assert_equal [ "noon", "midnight", "quarter to midnight", "half past noon" ], [ words.("11:55"), words.("23:58"), words.("23:40"), words.("12:30") ]
    about = Displays::Clockface.about(at("15:28"))
    assert_equal [ "afternoon", 105.0, at("15:30") ], [ about.part, about.angle, about.at ]
    assert_equal Displays::Clockface.about(at("15:24")), Displays::Clockface.about(at("15:36")), "the same frame for a quarter of an hour"
  end

  test "a day's events are blocks where they fall, side by side when they collide" do
    today = at("13:50").to_date
    days = [ [ "Today", [ event("9:00", "9:30", "Standup", ended: true), event("13:00", "14:30", "Lunch"), event("14:00", "14:45", "Vet"),
                          event("16:00", "17:00", "Dentist"), { all_day: true, title: "Recycling" } ], today ],
             [ "Tomorrow", [ event("20:00", "23:59", "Party", day: 1) ], today + 1 ] ]
    plan = Displays::Dayplan.layout(days, at("13:50"), height: 320, line: 20)
    assert_equal [ 8, 24 ], [ plan.from, plan.to ]
    standup, lunch, vet, dentist = plan.columns.first.blocks
    assert_equal [ 20, 20 ], [ standup.top, standup.height ], "an hour is 20 pixels, and half an hour is still a line tall"
    assert_equal [ [ 0, 2 ], [ 1, 2 ], [ 0, 1 ] ], [ lunch, vet, dentist ].map { |b| [ b.lane, b.lanes ] }
    assert_equal [ true, true, false, false ], [ standup.ended, lunch.current, vet.current, dentist.current ]
    assert_equal [ 117, nil ], plan.columns.map(&:now)
    assert_equal [ [ "Recycling" ], 1 ], [ plan.columns.first.all_day.map { |e| e[:title] }, plan.all_day_rows ]
    assert_equal 320, plan.columns.last.blocks.first.then { |b| b.top + b.height }
  end

  test "today alone shows what is left of it" do
    days = [ [ "Today", [ event("9:00", "9:30", "Standup", ended: true), event("16:00", "17:00", "Dentist") ], at("13:50").to_date ] ]
    plan = Displays::Dayplan.layout(days, at("13:50"), height: 300, line: 20)
    assert_equal [ 12, 18 ], [ plan.from, plan.to ]
    assert_equal [ "Dentist" ], plan.columns.first.blocks.map { |b| b.event[:title] }
  end
end
