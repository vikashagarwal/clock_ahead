# frozen_string_literal: true

module ClockAhead
  # Finds the tests that pass today and fail later.
  #
  # 1. Run everything today, then on each later date.
  # 2. Run each suspect again, today and on its date. Only a test that passes and fails the same way again counts;
  #    the others are flaky or depend on other tests.
  # 3. A suspect of a certain hour runs on the same day at the usual time too, to see if the hour or the date matters.
  # 4. Halve the days in between until the first failing day is known, running only the suspects.
  class Search
    # `day` is the first failing day found: the test passed on the day before. `time` is set instead when the test only
    # fails at that time of day. `passes_again` is a later date tried on which the test passed.
    Finding = Struct.new(:id, :name, :location, :error, :day, :time, :seen_on, :passes_again, :clue, keyword_init: true)
    Result = Struct.new(:today, :total, :already_failing, :findings, :unconfirmed, :ignored, :not_started, :runs,
                        keyword_init: true)

    def initialize(suite, moments, today: Date.today, first_day: true, ignore: [], progress: ->(_) {})
      @suite = suite
      # Plain dates first: a test that fails on one of them is reported with its date, not with an hour.
      @moments = moments.uniq.sort_by { |moment| [moment.time ? 1 : 0, moment.date, moment.time.to_s] }
      @today = today
      @first_day = first_day
      @ignore = ignore
      @progress = progress
    end

    def call
      @progress.call("Running the whole suite #{@moments.size + 1} times: today, #{@moments.join(", ")}")
      now = run(Moment.new(@today))
      raise Error, no_tests(now) unless now.started?
      raise Error, "No test passes today, so there is nothing to check. The end of the output:\n#{now.tail}" if now.passed.empty?

      suspects, not_started = look_ahead(now)
      ignored = suspects.keys.select { |id| @ignore.any? { |text| now[id][:name].include?(text) } }
      ignored.each { |id| suspects.delete(id) }
      confirmed = suspects.empty? ? {} : confirm(suspects)
      hourly = only_at_that_hour(confirmed)
      findings = hourly.map { |id| finding(confirmed[id], id, time: confirmed[id].moment.time) }
      findings += first_days(confirmed.keys - hourly, confirmed).map { |id, day| finding(confirmed[id], id, day: day) }
      Result.new(
        today: @today, total: now.results.size, already_failing: now.failed.map { |id| now[id] },
        findings: findings.sort_by { |found| [found.day || found.seen_on.date, found.id] },
        unconfirmed: (suspects.keys - confirmed.keys).map { |id| now[id] }, ignored: ignored.size,
        not_started: not_started, runs: @suite.runs
      )
    end

    private

    # The first moment each suspect failed at, and the runs in which the suite did not even start.
    def look_ahead(now)
      passing = now.passed
      @later, not_started = @moments.map { |moment| run(moment, expected: now.results.size) }.partition(&:started?)
      suspects = @later.each_with_object({}) do |later, found|
        (later.failed & passing).each { |id| found[id] ||= later.moment }
      end
      [suspects, not_started]
    end

    # { id => the run in which it failed again }
    def confirm(suspects)
      @progress.call("Checking #{count(suspects.size, "suspect")} again, today and later")
      fine_today = @suite.run(Moment.new(@today), only: suspects.keys).passed
      suspects.group_by { |_, moment| moment }.each_with_object({}) do |(moment, pairs), confirmed|
        ids = pairs.map(&:first) & fine_today
        next if ids.empty?

        again = @suite.run(moment, only: ids)
        (again.failed & ids).each { |id| confirmed[id] = again }
      end
    end

    # The tests that failed at a certain hour and pass on the same day at the usual time.
    def only_at_that_hour(confirmed)
      timed = confirmed.select { |_, run| run.moment.time }
      timed.group_by { |_, run| run.moment.date }.flat_map do |date, pairs|
        ids = pairs.map(&:first)
        @progress.call("Checking #{count(ids.size, "test")} on #{date} at the usual time")
        ids & @suite.run(Moment.new(date), only: ids).passed
      end
    end

    # { id => first failing day }, or nil as the day when it was not searched for.
    def first_days(ids, confirmed)
      return ids.to_h { |id| [id, nil] } unless @first_day

      passes = ids.to_h { |id| [id, @today] }
      fails = ids.to_h { |id| [id, confirmed[id].moment.date] }
      # Tomorrow first: a test that fails as soon as the clock moves is a case of its own, see Report.
      day = @today + 1 unless ids.empty?
      while day
        between = ids.select { |id| passes[id] < day && day < fails[id] }
        unless between.empty?
          @progress.call("Looking for the first failing day: #{day}")
          failed = between - @suite.run(Moment.new(day), only: between).passed
          between.each { |id| (failed.include?(id) ? fails : passes)[id] = day }
        end
        open = ids.find { |id| fails[id] - passes[id] > 1 }
        day = open && passes[open] + (fails[open] - passes[open]).to_i / 2
      end
      fails
    end

    def finding(run, id, day: nil, time: nil)
      result = run[id]
      again = @later.find { |later| !later.moment.time && later.moment.date > run.moment.date && later.passed?(id) } unless time
      Finding.new(id: id, name: result[:name], location: result[:location], error: result[:error], day: day, time: time,
                  seen_on: run.moment, passes_again: again&.moment&.date, clue: Clue.find(result[:location], day))
    end

    def run(moment, expected: nil)
      run = @suite.run(moment)
      failed = run.failed.size
      text = "#{moment}  #{run.started? ? "#{count(run.results.size, "test")}, #{failed} failing" : "the suite did not start"}"
      missing = expected && run.started? ? expected - run.results.size : 0
      text += ", #{missing} did not run" if missing.positive?
      @progress.call(moment.date == @today ? "#{text} (today)" : text)
      run
    end

    def count(number, word)
      "#{number} #{word}#{"s" unless number == 1}"
    end

    def no_tests(run)
      "No test results from: #{@suite.command.join(" ")}\n#{run.tail}"
    end
  end
end
