# frozen_string_literal: true

require "json"

module ClockAhead
  # The result as text for the terminal, and as data. Markdown says the same in its own format.
  class Report
    def initialize(result, command)
      @result = result
      @command = command
    end

    def problems?
      !(@result.findings.empty? && @result.not_started.empty?)
    end

    def text
      parts = [headline, *dated.map { |finding| item(finding, timing(finding), clue(finding)) }]
      parts.push(heading(at_once_headline), *at_once.map { |finding| item(finding, clue(finding)) }) unless at_once.empty?
      parts.push(heading(hourly_headline), *hourly.map { |finding| item(finding, hours(finding)) }) unless hourly.empty?
      parts.concat(@result.not_started.flat_map { |run| not_started(run) })
      parts.concat(how_to_fix) unless @result.findings.empty?
      parts.concat(unconfirmed) unless @result.unconfirmed.empty?
      parts << "Left out with --ignore: #{@result.ignored}" if @result.ignored.positive?
      parts.concat(already_failing) unless @result.already_failing.empty?
      "#{parts.compact.join("\n\n")}\n"
    end

    def json
      JSON.pretty_generate(
        version: VERSION, today: @result.today, command: @command, tests: @result.total, runs: @result.runs,
        already_failing: @result.already_failing.map { |test| test[:name] }, ignored: @result.ignored,
        findings: @result.findings.map { |finding| finding.to_h.merge(immediate: immediate?(finding), clue: finding.clue&.to_h) },
        unconfirmed: @result.unconfirmed.map { |test| test[:name] },
        not_started: @result.not_started.map { |run| { date: run.moment, output: run.tail } }
      )
    end

    private

    # How each part looks. Markdown replaces these.

    def heading(text)
      text
    end

    def item(finding, *details)
      lines = [location(finding), finding.error, *details].compact
      ["  #{finding.name}", *lines.map { |line| "    #{line}" }].join("\n")
    end

    def list(names)
      names.map { |name| "  #{name}" }.join("\n")
    end

    def code(text)
      text.gsub(/^/, "  ")
    end

    def output(text)
      text.gsub(/^/, "    ")
    end

    # Which test belongs where.

    def hourly
      @result.findings.select(&:time)
    end

    # Tests that fail at +1 day are listed apart. Most of them don't have a date in them, see at_once_headline.
    def at_once
      @result.findings.select { |finding| immediate?(finding) }
    end

    def dated
      @result.findings - hourly - at_once
    end

    # A test that passes again later has a problem with tomorrow, such as a Sunday, and not with every other day.
    def immediate?(finding)
      finding.day == @result.today + 1 && finding.passes_again.nil?
    end

    # What it says.

    def headline
      return "No test breaks at the dates and times tried." unless problems?
      return (@result.findings.empty? ? heading("The suite does not start on a later date.") : nil) if dated.empty?

      heading(dated.size == 1 ? "1 test passes today and will break:" : "#{dated.size} tests pass today and will break:")
    end

    def at_once_headline
      one = at_once.size == 1
      "#{one ? "1 test breaks" : "#{at_once.size} tests break"} as soon as the clock moves by a day. Either #{one ? "it goes" : "they go"} " \
        "off tomorrow, or #{one ? "it compares" : "they compare"} Ruby's clock\nwith one that did not move, such as another program's:"
    end

    def hourly_headline
      "#{hourly.size == 1 ? "1 test breaks" : "#{hourly.size} tests break"} at another time of day:"
    end

    def location(finding)
      finding.location&.delete_prefix("#{Dir.pwd}/")
    end

    def timing(finding)
      again = " Passes again on #{day(finding.passes_again)}." if finding.passes_again
      return "Fails on #{day(finding.seen_on.date)}.#{again}" unless finding.day

      ahead = (finding.day - @result.today).to_i
      "Breaks on #{day(finding.day)}, #{ahead == 1 ? "tomorrow" : "in #{ahead} days"}.#{again}"
    end

    def hours(finding)
      "Fails at #{finding.time}, but not at the time of day it is now."
    end

    def day(date)
      date.strftime("%A %Y-%m-%d")
    end

    def clue(finding)
      clue = finding.clue
      "Look at line #{clue.line}: #{clue.date} is #{clue.relation}." if clue
    end

    def not_started(run)
      ["On #{run.moment} no test ran. The end of the output:", output(run.tail)]
    end

    def how_to_fix
      first = (dated + at_once + hourly).first
      moment = first.day || first.seen_on
      moment = "\"#{moment}\"" if first.time
      ["To see a failure with the normal output, or to check a fix:\n#{code("clock_ahead exec #{moment} -- #{@command.join(" ")}")}"]
    end

    def unconfirmed
      ["Failed once on a later date, but not the same way again. Flaky, or dependent on other tests:\n" \
        "#{list(@result.unconfirmed.map { |test| test[:name] })}"]
    end

    def already_failing
      failing = @result.already_failing
      more = "\n  and #{failing.size - 10} more" if failing.size > 10
      ["#{failing.size == 1 ? "1 test fails today already and was" : "#{failing.size} tests fail today already and were"} left out:\n" \
        "#{list(failing.first(10).map { |test| test[:name] })}#{more}"]
    end
  end
end
