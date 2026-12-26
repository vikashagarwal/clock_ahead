# frozen_string_literal: true

require "date"

module ClockAhead
  # When to run the tests: on a date, at a given time ("23:30") or, as usual, at the same time of day as now.
  Moment = Struct.new(:date, :time) do
    def to_s
      [date, time].compact.join(" ")
    end
  end

  # Turns "+30d", "2027-01-04" or "+1d 23:30" into moments.
  module Dates
    DEFAULT = ["+30d", "+1y"].freeze
    # Late evening and just after midnight: the hours in which the date differs between time zones, and in which
    # "an hour from now" or "an hour ago" is another day.
    HOURS = ["23:30", "00:30"].freeze

    module_function

    def parse(text, today: Date.today)
      day, time = text.match(/\A(\S+?)(?:[ T](\d\d?:\d\d))?\z/)&.captures
      date =
        case day
        when /\A\+(\d+)d\z/ then today + $1.to_i
        when /\A\+(\d+)w\z/ then today + $1.to_i * 7
        when /\A\+(\d+)m\z/ then today >> $1.to_i
        when /\A\+(\d+)y\z/ then today >> $1.to_i * 12
        when /\A\d{4}-\d{2}-\d{2}\z/ then Date.strptime(day, "%Y-%m-%d")
        else raise Error, "I can't read the date #{text.inspect}. Use +30d, +2w, +6m, +1y or 2027-01-04, " \
                          "with a time if you need one: \"+1d 23:30\"."
        end
      raise Error, "#{date} is not after today (#{today})." unless date > today

      Moment.new(date, time && time_of_day(time))
    rescue Date::Error
      raise Error, "#{text} is not a date in the calendar."
    end

    def time_of_day(text)
      hour, minute = text.split(":").map(&:to_i)
      raise Error, "#{text} is not a time of day." if hour > 23 || minute > 59

      format("%02d:%02d", hour, minute)
    end

    # Moments at which date code often goes wrong although the days around them are fine.
    def edges(today: Date.today)
      days = (1..1500).lazy.map { |n| today + n }
      # The next Saturday, Sunday and Monday. The weekday of today is covered by the run of today.
      week = days.first(6).select { |day| [6, 0, 1].include?(day.wday) }
      month_start = days.find { |day| day.day == 1 }
      month_end = days.find { |day| day.day == 31 }
      # The 3rd too: around New Year, "a few days ago" and "this week" are in the other year.
      new_year = days.select { |day| day.month == 1 && [1, 3].include?(day.day) }.first(2)
      leap_day = days.find { |day| day.month == 2 && day.day == 29 } # none within 1500 days around the year 2100
      clock_changes = days.first(366).select { |day| utc_offset(day) != utc_offset(day + 1) }
      dates = [*week, month_start, month_end, *new_year, leap_day, *clock_changes].compact.uniq.sort
      dates.map { |date| Moment.new(date) } + HOURS.map { |time| Moment.new(today + 1, time) }
    end

    def utc_offset(day)
      Time.local(day.year, day.month, day.day).utc_offset
    end

    # The seconds from now to that moment.
    def offset(moment, now: Time.now)
      date = moment.date
      clock = moment.time ? moment.time.split(":").map(&:to_i) : [now.hour, now.min, now.sec]
      (Time.local(date.year, date.month, date.day, *clock) - now).round
    end
  end
end
