# frozen_string_literal: true

# Loaded when Date appears. Date.today is easy to move. The harder part: Date.parse("Monday") or
# Date.strptime("12-25", "%m-%d") fill the missing parts from today's date, and Ruby does that in C with the system
# clock. So the missing parts are filled in here first, by the rules of rt_complete_frags in Ruby's date_core.c.
module ClockAhead
  module Child
    module PartialDates
      TIME = [:hour, :min, :sec].freeze
      # The kinds of date Ruby knows, in its order. The one with the most parts given wins, the first one on a tie.
      KINDS = [
        [:time, TIME],
        [:given, [:jd]],
        [:date, [:year, :yday, *TIME]],
        [:date, [:year, :mon, :mday, *TIME]],
        [:date, [:cwyear, :cweek, :cwday, *TIME]],
        [:wday, [:wday, *TIME]],
        [:date, [:year, :wnum0, :wday, *TIME]],
        [:date, [:year, :wnum1, :wday, *TIME]],
        [:given, [:cwyear, :cweek, :wday, *TIME]],
        [:given, [:year, :wnum0, :cwday, *TIME]],
        [:given, [:year, :wnum1, :cwday, *TIME]]
      ].freeze
      DIRECTIVES = {
        year: "%Y", mon: "%m", mday: "%d", yday: "%j", cwyear: "%G", cweek: "%V", cwday: "%u", wday: "%w",
        wnum0: "%U", wnum1: "%W", hour: "%H", min: "%M", sec: "%S", sec_fraction: "%N", zone: "%z"
      }.freeze

      module_function

      # The complete date as [string, format] for strptime, or nil when Ruby needs no part of today's date.
      def complete(klass, parts)
        return if parts.nil? || parts[:seconds]

        kind, names = KINDS.max_by.with_index { |(_, list), index| [list.count { |name| parts[name] }, -index] }
        today = Child.today
        case kind
        when :date
          missing = names.take_while { |name| parts[name].nil? }
          return if missing.empty?

          parts = missing.to_h { |name| [name, today.public_send(name)] }.merge(parts)
        when :wday
          parts = on(today - today.wday + parts[:wday], parts)
        when :time
          return unless klass <= DateTime && names.any? { |name| parts[name] }

          parts = on(today, parts)
        else
          return
        end
        format(parts)
      end

      def on(day, parts)
        parts.reject { |name, _| name == :wday }.merge(year: day.year, mon: day.mon, mday: day.mday)
      end

      def format(parts)
        known = DIRECTIVES.select { |name, _| parts[name] }
        [known.keys.map { |name| name == :sec_fraction ? digits(parts[name]) : parts[name] }.join(" "), known.values.join(" ")]
      end

      def digits(fraction)
        length = (1..40).find { |count| (fraction * 10**count).denominator == 1 } || 40
        (fraction * 10**length).to_i.to_s.rjust(length, "0")
      end
    end

    def self.today(start = Date::ITALY)
      now = Time.clock_ahead_now
      Date.civil(now.year, now.month, now.day, start)
    end
  end
end

class << Date
  alias_method :clock_ahead_real_today, :today
  def today(start = Date::ITALY)
    now = Time.clock_ahead_now
    civil(now.year, now.month, now.day, start)
  end
end

class << DateTime
  alias_method :clock_ahead_real_now, :now
  def now(start = Date::ITALY)
    now = Time.clock_ahead_now
    civil(now.year, now.month, now.day, now.hour, now.min, now.sec + now.subsec, Rational(now.utc_offset, 86_400), start)
  end
end

[Date, DateTime].each do |klass|
  klass.singleton_class.class_eval do
    alias_method :clock_ahead_real_strptime, :strptime
    alias_method :clock_ahead_real_parse, :parse

    # Without a format the date has to be complete, so there is nothing to fill in.
    define_method(:strptime) do |*args|
      string, format, *start = args
      completed = ClockAhead::Child::PartialDates.complete(self, _strptime(string, format)) if format
      completed ? clock_ahead_real_strptime(*completed, *start) : clock_ahead_real_strptime(*args)
    end

    define_method(:parse) do |*args, **limit|
      string, comp, *start = args
      completed = ClockAhead::Child::PartialDates.complete(self, _parse(string, args.size < 2 || comp, **limit)) if string
      completed ? clock_ahead_real_strptime(*completed, *start) : clock_ahead_real_parse(*args, **limit)
    end
  end
end
