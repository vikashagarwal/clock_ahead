# frozen_string_literal: true

require "test_helper"

class DatesTest < Minitest::Test
  TODAY = Date.new(2026, 12, 26)

  def test_reads_relative_and_fixed_dates
    expected = { "+30d" => "2027-01-25", "+2w" => "2027-01-09", "+2m" => "2027-02-26", "+1y" => "2027-12-26", "2028-02-29" => "2028-02-29" }
    expected.each { |text, date| assert_equal date, ClockAhead::Dates.parse(text, today: TODAY).to_s }
  end

  def test_reads_a_time_of_day
    expected = { "+1d 23:30" => "2026-12-27 23:30", "2027-01-05 0:30" => "2027-01-05 00:30", "+1w" => "2027-01-02" }
    expected.each { |text, moment| assert_equal moment, ClockAhead::Dates.parse(text, today: TODAY).to_s }
    ["23:30", "+1d 24:00", "+1d 12:60", "+1d 9", "+1d  23:30"].each do |text|
      assert_raises(ClockAhead::Error, text) { ClockAhead::Dates.parse(text, today: TODAY) }
    end
  end

  def test_refuses_what_is_not_a_later_date
    ["tomorrow", "30", "2027-02-30", "2026-12-26", "2020-01-01", "+0d"].each do |text|
      assert_raises(ClockAhead::Error, text) { ClockAhead::Dates.parse(text, today: TODAY) }
    end
  end

  def test_edges
    hours = ["2026-12-27 23:30", "2026-12-27 00:30"]
    in_zone("UTC") do # 26 December 2026 is a Saturday
      assert_equal %w[2026-12-27 2026-12-28 2026-12-31 2027-01-01 2027-01-03 2028-02-29] + hours, edges(TODAY)
      assert_equal %w[2027-03-06 2027-03-07 2027-03-08 2027-03-31 2027-04-01 2028-01-01 2028-01-03 2028-02-29], edges(Date.new(2027, 3, 2))[0..-3]
    end
    in_zone("America/New_York") { assert_equal %w[2027-03-14 2027-11-07], edges(TODAY) - in_zone("UTC") { edges(TODAY) } }
  end

  def test_offset_keeps_the_time_of_day_across_a_change_to_summer_time
    in_zone("America/New_York") do
      now = Time.local(2027, 3, 1, 9, 30)
      assert_equal Time.local(2027, 4, 1, 9, 30), now + ClockAhead::Dates.offset(ClockAhead::Moment.new(Date.new(2027, 4, 1)), now: now)
      assert_equal Time.local(2027, 4, 1, 23, 30), now + ClockAhead::Dates.offset(ClockAhead::Moment.new(Date.new(2027, 4, 1), "23:30"), now: now)
    end
  end

  private

  def edges(today)
    ClockAhead::Dates.edges(today: today).map(&:to_s)
  end

  def in_zone(zone)
    before = ENV["TZ"]
    ENV["TZ"] = zone
    yield
  ensure
    ENV["TZ"] = before
  end
end
