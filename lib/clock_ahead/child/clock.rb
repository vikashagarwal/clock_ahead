# frozen_string_literal: true

# Loaded into the test process with RUBYOPT=-r, before Bundler and before the app. It moves Ruby's clock by
# CLOCK_AHEAD_OFFSET seconds; the clock keeps running from there.
#
# This file must not require any library. Date, JSON and others are gems too: loading one here would clash with the
# version in the app's Gemfile. Classes that load later are patched when they appear, see `wait_for`.
#
# Methods are replaced with alias_method and not with prepend, because Timecop and Active Support's travel_to use
# alias_method on the same methods. A prepended module would hide their changes.
module ClockAhead
  module Child
    OFFSET = Integer(ENV.fetch("CLOCK_AHEAD_OFFSET", "0"))
    MODULE_NAME = Module.instance_method(:name)

    WALL_CLOCKS = [
      Process::CLOCK_REALTIME,
      (Process::CLOCK_REALTIME_COARSE if Process.const_defined?(:CLOCK_REALTIME_COARSE)),
      :GETTIMEOFDAY_BASED_CLOCK_REALTIME,
      :TIME_BASED_CLOCK_REALTIME
    ].compact.freeze
    UNITS = {
      second: 1, millisecond: 1_000, microsecond: 1_000_000, nanosecond: 1_000_000_000,
      float_second: 1, float_millisecond: 1_000, float_microsecond: 1_000_000
    }.freeze

    @waiting = {}

    class << self
      # Runs the block once the class exists and has that method: now, or at the end of a `class ... end`.
      def wait_for(name, method = nil, &block)
        if Object.const_defined?(name) && ready?(Object.const_get(name), method)
          block.call
        else
          @waiting[name] = [method, block]
          @trace ||= TracePoint.new(:end) { |point| loaded(point.self) }
          @trace.enable unless @trace.enabled?
        end
      end

      def stop_waiting_for(*names)
        names.each { |name| @waiting.delete(name) }
        @trace.disable if @trace && @waiting.empty?
      end

      private

      def loaded(mod)
        name = MODULE_NAME.bind(mod).call
        method, block = @waiting[name] if name
        return unless block && ready?(mod, method)

        @waiting.delete(name)
        @trace.disable if @waiting.empty?
        block.call
      end

      def ready?(mod, method)
        method.nil? || mod.method_defined?(method) || mod.private_method_defined?(method)
      end
    end
  end
end

module Process
  class << self
    alias_method :clock_ahead_real_clock_gettime, :clock_gettime

    def clock_gettime(clock, unit = :float_second)
      value = clock_ahead_real_clock_gettime(clock, unit)
      return value unless ClockAhead::Child::WALL_CLOCKS.include?(clock)

      per_second = ClockAhead::Child::UNITS[unit || :float_second]
      per_second ? value + ClockAhead::Child::OFFSET * per_second : value
    end
  end
end

class << Time
  alias_method :clock_ahead_real_now, :now
  alias_method :clock_ahead_real_new, :new

  # The moved clock, also while Timecop or travel_to have replaced `now`. It reads the system clock itself, because
  # Time.now calls Time.new in Ruby 3.1, and that is replaced below.
  def clock_ahead_now(**options)
    seconds, rest = Process.clock_ahead_real_clock_gettime(Process::CLOCK_REALTIME, :nanosecond).divmod(1_000_000_000)
    at(seconds + ClockAhead::Child::OFFSET, rest, :nsec, **options)
  end

  def now(**options)
    clock_ahead_now(**options)
  end

  # Time.new without a date means "now". Everything else is a given time and stays as it is.
  def new(*args, **options)
    if args.empty? && (options.keys - [:in]).empty? && instance_method(:initialize).owner.equal?(Time)
      clock_ahead_now(**options)
    else
      clock_ahead_real_new(*args, **options)
    end
  end
end

# The operating system stamps files with the real clock. Without this, a file a test has just written looks weeks old,
# and tests of file watchers and caches fail for no good reason. So file times move by the same amount.
[File.singleton_class, File, File::Stat].each do |owner|
  owner.class_eval do
    [:atime, :mtime, :ctime, :birthtime].each do |name|
      next unless method_defined?(name)

      real = :"clock_ahead_real_#{name}"
      alias_method real, name
      define_method(name) { |*args| __send__(real, *args) + ClockAhead::Child::OFFSET }
    end
  end
end

class << File
  [:utime, :lutime].each do |name|
    next unless method_defined?(name)

    real = :"clock_ahead_real_#{name}"
    alias_method real, name
    define_method(name) do |atime, mtime, *paths|
      atime, mtime = [atime, mtime].map { |time| time && time - ClockAhead::Child::OFFSET }
      __send__(real, atime, mtime, *paths)
    end
  end
end

ClockAhead::Child.wait_for("Date") { load File.join(__dir__, "date.rb") }
ClockAhead::Child.wait_for("OpenSSL::SSL::SSLSocket") { load File.join(__dir__, "openssl.rb") }

unless ENV["CLOCK_AHEAD_DATABASE"] == "0"
  {
    ["Mysql2::Client", :query] => [:MySQL, :follow_mysql2],
    ["Mysql2::Statement", :execute] => [:MySQL, :follow_mysql2_statements],
    ["Trilogy", :query] => [:MySQL, :follow_trilogy],
    ["PG::Connection", :exec] => [:SQL, :follow_postgres],
    ["SQLite3::Database", :execute] => [:SQL, :follow_sqlite],
    ["SQLite3::Statement", :execute] => [:SQL, :follow_sqlite_statements]
  }.each do |(name, method), (part, follow)|
    ClockAhead::Child.wait_for(name, method) do
      load File.join(__dir__, "#{part.downcase}.rb") unless ClockAhead::Child.const_defined?(part, false)
      ClockAhead::Child.public_send(follow)
    end
  end
end

if ENV["CLOCK_AHEAD_LOG"]
  # RSpec loads its recorder through SPEC_OPTS. The others have no such setting, so their recorders wait for them.
  ClockAhead::Child.wait_for("Minitest::Test") { load File.join(__dir__, "minitest.rb") }
  ClockAhead::Child.wait_for("Test::Unit::TestCase", :run) { load File.join(__dir__, "test_unit.rb") }
  ClockAhead::Child.wait_for("Cucumber::Runtime", :run!) { load File.join(__dir__, "cucumber.rb") }
end
