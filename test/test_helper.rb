# frozen_string_literal: true

require "clock_ahead"
require "minitest/autorun"
require "stringio"

module SampleProjects
  TODAY = Date.today
  LAST_GOOD_DAY = TODAY + 12

  # What both sample suites check, in the words of each framework. `flaky` fails only in the second test run.
  SETUP = <<~RUBY
    require "date"
    require "tempfile"
    LAST_GOOD_DAY = Date.new(#{LAST_GOOD_DAY.year}, #{LAST_GOOD_DAY.month}, #{LAST_GOOD_DAY.day})
    RUNS = File.exist?("runs") ? File.read("runs").to_i + 1 : 1
    File.write("runs", RUNS)

    def fresh_file_is_new?
      Tempfile.create("fresh") { |file| (Time.now - File.mtime(file.path)).abs < 60 }
    end
  RUBY

  MINITEST = <<~RUBY
    #{SETUP}
    require "minitest/autorun"

    class SampleTest < Minitest::Test
      def test_fine; assert_equal 2, 1 + 1; end
      def test_file_time; assert fresh_file_is_new?; end
      def test_coupon; assert_operator Date.today, :<=, LAST_GOOD_DAY, "coupon expired"; end
      def test_other_clock; assert_equal `date +%F`.strip, Time.now.strftime("%F"); end
      def test_flaky; refute_equal 2, RUNS; end
      def test_broken; flunk; end
      def test_skipped; skip; end
    end
  RUBY

  RSPEC = <<~RUBY
    #{SETUP}
    RSpec.describe "Sample" do
      it("is fine") { expect(1 + 1).to eq 2 }
      it("has new files") { expect(fresh_file_is_new?).to be true }
      it("takes the coupon") { raise "coupon expired" if Date.today > LAST_GOOD_DAY }
      it("agrees with the other clock") { expect(Time.now.strftime("%F")).to eq `date +%F`.strip }
      it("is flaky") { expect(RUNS).not_to eq 2 }
      it("is broken") { expect(1).to eq 2 }
      it("is skipped") { skip }
    end
  RUBY

  TEST_UNIT = <<~RUBY
    #{SETUP}
    require "test/unit"

    class SampleTest < Test::Unit::TestCase
      def test_fine; assert_equal 2, 1 + 1; end
      def test_file_time; assert fresh_file_is_new?; end
      data("one" => 1, "two" => 2)
      def test_data(number); assert_operator number, :<, Date.today > LAST_GOOD_DAY ? 2 : 3; end
      def test_coupon; assert_operator Date.today, :<=, LAST_GOOD_DAY, "coupon expired"; end
      def test_other_clock; assert_equal `date +%F`.strip, Time.now.strftime("%F"); end
      def test_flaky; assert_not_equal 2, RUNS; end
      def test_broken; flunk; end
      def test_skipped; omit "not now"; end
      def test_pending; pend "later"; end
    end
  RUBY

  FEATURE = <<~GHERKIN
    Feature: Sample
      Scenario: is fine
        Then it is fine

      Scenario: takes the coupon
        Then the coupon is valid

      Scenario: agrees with the other clock
        Then the clocks agree

      Scenario: is flaky
        Then this is not run 2

      Scenario: is broken
        Then it is broken

      Scenario Outline: counts
        Then <number> is below 3 until the coupon expires
        Examples:
          | number |
          | 1      |
          | 2      |
  GHERKIN

  STEPS = <<~RUBY
    #{SETUP}
    Then("it is fine") {}
    Then("the coupon is valid") { raise "coupon expired" if Date.today > LAST_GOOD_DAY }
    Then("the clocks agree") { raise "clocks differ" unless Time.now.strftime("%F") == `date +%F`.strip }
    Then("this is not run {int}") { |run| raise "flaky" if RUNS == run }
    Then("it is broken") { raise "broken" }
    Then("{int} is below {int} until the coupon expires") { |number, _| raise "too high" if number > (Date.today > LAST_GOOD_DAY ? 1 : 2) }
  RUBY

  def in_project(files)
    Dir.mktmpdir do |dir|
      Dir.chdir(dir) do
        files.each do |path, text|
          FileUtils.mkdir_p(File.dirname(path))
          File.write(path, text)
        end
        yield
      end
    end
  end

  def clock_ahead(*args)
    out = StringIO.new
    err = StringIO.new
    status = ClockAhead::CLI.new(args, out: out, err: err).call
    [status, out.string, err.string]
  end
end
