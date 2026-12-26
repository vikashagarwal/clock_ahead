# frozen_string_literal: true

module ClockAhead
  # Looks for the date in the test file that explains why a test breaks on a certain day: that day itself, the day
  # before, or a day that is whole months away, such as a fixed "today" next to data made with 1.month.ago.
  # Says nothing when there is none: a wrong hint costs more time than no hint.
  module Clue
    Found = Struct.new(:line, :date, :relation, keyword_init: true)

    DATES = [
      /\b(20\d\d)-(\d\d?)-(\d\d?)(?!\d)/,
      /\b(?:Date|Time|DateTime)(?:\.zone)?\.(?:new|local|utc|gm|mktime|civil)\(\s*(20\d\d),\s*(\d\d?),\s*(\d\d?)/
    ].freeze
    MONTHS = (1..24).freeze

    module_function

    def find(location, day)
      file, line = location.to_s.match(/\A(.+?):(\d+)/)&.captures
      return unless day && file && File.file?(file)

      lines = File.readlines(file, encoding: "UTF-8").map { |text| text.scrub("?") }
      return unless lines[line.to_i - 1]

      in_test = body(lines, line.to_i - 1)
      in_lines(lines, in_test) { |date| relation(date, day) } ||
        # A let or a constant elsewhere in the file: only an exact match, or chance would find something too often.
        in_lines(lines, lines.each_index.to_a - in_test) { |date| exact(date, day) }
    end

    # The test's first line and the lines below it that are indented deeper.
    def body(lines, first)
      depth = lines[first][/\A\s*/].size
      last = (first + 1...lines.size).find { |index| !lines[index].strip.empty? && lines[index][/\A\s*/].size <= depth }
      (first...(last || lines.size)).to_a
    end

    def in_lines(lines, indexes)
      indexes.each do |index|
        next if lines[index].lstrip.start_with?("#")

        dates(lines[index]).each do |date|
          relation = yield(date)
          return Found.new(line: index + 1, date: date, relation: relation) if relation
        end
      end
      nil
    end

    def dates(text)
      DATES.flat_map { |pattern| text.scan(pattern) }.map { |parts| parts.map(&:to_i) }
           .select { |parts| Date.valid_date?(*parts) }.map { |parts| Date.new(*parts) }
    end

    def exact(date, day)
      return "that day" if date == day

      "the day before" if date == day - 1
    end

    def relation(date, day)
      found = exact(date, day)
      return found if found

      near = [day, day - 1]
      count = MONTHS.find { |months| near.include?(date >> months) || near.include?(date << months) }
      "#{length(count)} #{date < day ? "before" : "after"}" if count
    end

    def length(months)
      number, word = (months % 12).zero? ? [months / 12, "year"] : [months, "month"]
      "#{number} #{word}#{"s" unless number == 1}"
    end
  end
end
