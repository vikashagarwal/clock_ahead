# frozen_string_literal: true

require "fileutils"
require "open3"
require "shellwords"
require "tmpdir"

module ClockAhead
  # Runs the project's own test command with the clock moved to a date, and reads back what each test did.
  class Suite
    CHILD = File.expand_path("child", __dir__)

    class Run
      attr_reader :moment, :results, :output

      def initialize(moment, results, output)
        @moment = moment
        @results = results
        @output = output
      end

      def started?
        !results.empty?
      end

      def failed
        ids(:failed)
      end

      def passed
        ids(:passed)
      end

      def passed?(id)
        results.key?(id) && results[id][:status] == :passed
      end

      # The end of the output without stack traces, which would push out the line that says what went wrong.
      def tail
        output.lines.reject { |line| line.strip.empty? || line.match?(/\A\s+(from |\d+: from )/) }.last(12).join.chomp
      end

      def [](id)
        results[id]
      end

      private

      def ids(status)
        results.select { |_, result| result[:status] == status }.keys
      end
    end

    attr_reader :command, :runs

    def initialize(command, today: Date.today, database: true, echo: nil)
      @command = command
      @today = today
      @database = database
      @echo = echo
      @seed = ENV["SEED"] || rand(1..65_535).to_s
      @runs = 0
    end

    # Runs the whole suite, or only the tests with the given ids.
    def run(moment, only: nil)
      @runs += 1
      Dir.mktmpdir("clock_ahead") do |dir|
        log = File.join(dir, "results")
        FileUtils.touch(log)
        env = environment(moment, dir).merge("CLOCK_AHEAD_LOG" => log)
        if only
          list = File.join(dir, "only")
          File.binwrite(list, Marshal.dump(only))
          env["CLOCK_AHEAD_ONLY"] = list
        end
        output = capture(env)
        Run.new(moment, read(log), output)
      end
    end

    # Runs the command at that moment with its normal output, for working on a fix.
    def exec(moment)
      Dir.mktmpdir("clock_ahead") do |dir|
        done = system(environment(moment, dir, record: false), *command)
        raise Error, "The command was not found: #{command.first}" if done.nil?

        return done ? 0 : ($?.exitstatus || 1)
      end
    end

    private

    def environment(moment, dir, record: true)
      child = child_path(dir)
      env = {
        "CLOCK_AHEAD_OFFSET" => (moment.date == @today ? 0 : Dates.offset(moment)).to_s,
        "CLOCK_AHEAD_DATABASE" => @database ? "1" : "0",
        "RUBYOPT" => [ENV["RUBYOPT"], "-r#{child}/clock.rb"].compact.join(" "),
        # The same order of tests on every date (Minitest; RSpec has its own setting).
        "SEED" => @seed,
        # Spring would run the tests in a server that started earlier, on the real clock.
        "DISABLE_SPRING" => "1",
        # Bootsnap's load path cache compares file times, which move with the clock.
        "DISABLE_BOOTSNAP_LOAD_PATH_CACHE" => "1"
      }
      return env unless record

      env["SPEC_OPTS"] = [
        ENV["SPEC_OPTS"], "--require", Shellwords.escape("#{child}/rspec.rb"),
        "--format", "ClockAhead::Child::RSpecRecorder", "--no-fail-fast"
      ].compact.join(" ")
      env
    end

    # RUBYOPT is split at spaces and has no way to quote them.
    def child_path(dir)
      return CHILD unless CHILD.match?(/\s/)
      raise Error, "The temporary folder #{dir} has a space in its path. Set TMPDIR to one without." if dir.match?(/\s/)

      copy = File.join(dir, "child")
      FileUtils.cp_r(CHILD, copy) unless File.directory?(copy)
      copy
    end

    def capture(env)
      output = +""
      Open3.popen2e(env, *command) do |stdin, out, _thread|
        stdin.close
        out.each_line do |line|
          @echo&.print(line)
          output << line
        end
      end
      output.scrub("?")
    rescue Errno::ENOENT
      raise Error, "The command was not found: #{command.first}"
    end

    def read(log)
      File.foreach(log, chomp: true).each_with_object({}) do |line, results|
        result = Marshal.load(line.unpack1("m0"))
        results[result[:id]] = result
      end
    end
  end
end
