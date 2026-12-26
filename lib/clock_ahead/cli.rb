# frozen_string_literal: true

require "optparse"

module ClockAhead
  class CLI
    NOTHING_FOUND = 0
    FOUND = 1
    FAILED = 2

    def initialize(argv, out: $stdout, err: $stderr)
      split = argv.index("--")
      @args = split ? argv[0...split] : argv.dup
      @command = split ? argv[(split + 1)..-1] : []
      @out = out
      @err = err
      @dates = []
      @ignore = []
      @first_day = true
      @database = true
      @edges = @verbose = @json = @markdown = @status = nil
    end

    def call
      parser.parse!(@args)
      return @status if @status
      raise Error, "#{RUBY_ENGINE} is not supported yet, only the standard Ruby." unless RUBY_ENGINE == "ruby"

      @command = guess_command if @command.empty?
      return exec if @args.first == "exec"
      raise Error, "I don't know #{@args.first.inspect}. Put the test command after --" unless @args.empty?

      search
    rescue Error, OptionParser::ParseError => error
      @err.puts "clock_ahead: #{error.message}"
      FAILED
    rescue Interrupt
      130
    end

    private

    def search
      moments = (@dates.empty? && !@edges ? Dates::DEFAULT : @dates).map { |text| Dates.parse(text) }
      moments |= Dates.edges if @edges
      @err.puts "clock_ahead #{VERSION}: #{@command.join(" ")}"
      suite = Suite.new(@command, database: @database, echo: (@err if @verbose))
      result = Search.new(suite, moments, first_day: @first_day, ignore: @ignore, progress: ->(line) { @err.puts line }).call
      report = Report.new(result, @command)
      File.write(@json, report.json) if @json
      File.write(@markdown, Markdown.new(result, @command).text) if @markdown
      @out.puts "", report.text
      report.problems? ? FOUND : NOTHING_FOUND
    end

    def exec
      raise Error, "Give one date: clock_ahead exec 2027-01-04 -- bundle exec rspec" unless @args.size == 2

      Suite.new(@command, database: @database).exec(Dates.parse(@args.last))
    end

    def guess_command
      return %w[bundle exec rspec] if Dir.exist?("spec")
      return %w[bin/rails test] if File.exist?("bin/rails") && Dir.exist?("test")
      return %w[bundle exec rake test] if Dir.exist?("test")
      return %w[bundle exec cucumber] if Dir.exist?("features")

      raise Error, "No spec, test or features folder here. Give the test command: clock_ahead -- bundle exec rspec"
    end

    def parser
      OptionParser.new do |options|
        options.banner = <<~TEXT
          Runs your tests with the clock moved ahead and lists those that will break, with the day they break.

          Usage:
            clock_ahead [options] [-- test command]
            clock_ahead exec DATE [-- test command]    run the command on that date, with its normal output

          Options:
        TEXT
        options.on("--on DATE", "A date to try: +30d, +2w, +6m, +1y or 2027-01-04, with a time if you",
                   "need one: \"+1d 23:30\". Can be repeated. Default: #{Dates::DEFAULT.join(" and ")}") { |date| @dates << date }
        options.on("--edges", "Also try the next weekend, Monday, start and end of a month, New Year, leap day,",
                   "changes to or from summer time, late evening and just after midnight") { @edges = true }
        options.on("--no-first-day", "Don't look for the first failing day (fewer runs)") { @first_day = false }
        options.on("--ignore TEXT", "Leave out tests with this text in their name. Can be repeated") { |text| @ignore << text }
        options.on("--no-database", "Leave the clock of MySQL, PostgreSQL and SQLite alone") { @database = false }
        options.on("--json FILE", "Also write the result as JSON") { |file| @json = file }
        options.on("--markdown FILE", "Also write the result as Markdown, for a CI summary or an issue") { |file| @markdown = file }
        options.on("--verbose", "Show the output of every test run") { @verbose = true }
        options.on("--version") { finish(VERSION) }
        options.on("-h", "--help") { finish(options.help) }
      end
    end

    def finish(text)
      @out.puts text
      @status = NOTHING_FOUND
    end
  end
end
