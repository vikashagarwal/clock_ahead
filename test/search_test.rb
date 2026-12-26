# frozen_string_literal: true

require "test_helper"

class SearchTest < Minitest::Test
  include SampleProjects

  BREAKS = SampleProjects::LAST_GOOD_DAY + 1

  def test_minitest
    in_project("sample_test.rb" => MINITEST) do
      status, out, err = clock_ahead("--json", "out.json", "--", "ruby", "sample_test.rb")
      assert_equal 1, status, err
      assert_report(out, coupon: "SampleTest#test_coupon", other: "SampleTest#test_other_clock", flaky: "SampleTest#test_flaky")
      assert_match(/sample_test\.rb:\d+/, out)
      assert_includes out, "coupon expired"
      report = JSON.parse(File.read("out.json"))
      assert_equal [["SampleTest#test_other_clock", true], ["SampleTest#test_coupon", false]], report["findings"].map { |f| f.values_at("id", "immediate") }
      assert_equal BREAKS.to_s, report["findings"].last["day"]
    end
  end

  def test_rspec
    in_project("spec/sample_spec.rb" => RSPEC, ".rspec" => "--format documentation\n--fail-fast\n--order random\n") do
      status, out, err = clock_ahead("--", "rspec")
      assert_equal 1, status, err
      assert_report(out, coupon: "Sample takes the coupon", other: "Sample agrees with the other clock", flaky: "Sample is flaky")
      assert_includes out, "./spec/sample_spec.rb:"
      assert_includes out, "RuntimeError: coupon expired"
    end
  end

  def test_nothing_found
    in_project("a_test.rb" => %(require "minitest/autorun"\nclass ATest < Minitest::Test\n  def test_a; assert true; end\nend\n)) do
      status, out, = clock_ahead("--on", "+3d", "--", "ruby", "a_test.rb")
      assert_equal 0, status
      assert_equal "No test breaks at the dates and times tried.", out.strip
    end
  end

  def test_a_suite_in_which_nothing_passes_is_not_good_news
    in_project("a_test.rb" => %(require "minitest/autorun"\nclass ATest < Minitest::Test\n  def test_a; flunk "no database"; end\nend\n)) do
      status, out, err = clock_ahead("--", "ruby", "a_test.rb")
      assert_equal [2, ""], [status, out]
      assert_match(/No test passes today.*no database/m, err)
    end
  end

  def test_a_suite_that_does_not_start_later
    in_project("a_test.rb" => <<~RUBY) do
      require "minitest/autorun"
      abort "licence expired" if Time.now > Time.at(#{(Time.now + 5 * 86_400).to_i})
      class ATest < Minitest::Test
        def test_a; assert true; end
      end
    RUBY
      status, out, = clock_ahead("--on", "+30d", "--", "ruby", "a_test.rb")
      assert_equal 1, status
      assert_includes out, "The suite does not start on a later date."
      assert_includes out, "licence expired"
    end
  end

  def test_without_the_first_day
    in_project("sample_test.rb" => MINITEST) do
      _, out, err = clock_ahead("--no-first-day", "--on", "+20d", "--", "ruby", "sample_test.rb")
      assert_includes out, "Fails on #{(TODAY + 20).strftime("%A %F")}."
      refute_includes err, "first failing day"
    end
  end

  def test_ignore
    in_project("sample_test.rb" => MINITEST) do
      status, out, = clock_ahead("--ignore", "test_other_clock", "--ignore", "coupon", "--on", "+20d", "--", "ruby", "sample_test.rb")
      assert_equal 0, status
      assert_includes out, "No test breaks at the dates and times tried."
      assert_includes out, "Left out with --ignore: 2"
    end
  end

  def test_a_test_that_fails_at_a_certain_hour
    hour = Time.now.hour == 23 ? 11 : 23
    files = { "a_test.rb" => <<~RUBY }
      require "minitest/autorun"
      class ATest < Minitest::Test
        def test_hour; refute_equal #{hour}, Time.now.hour; end
        def test_date; assert_operator Time.now, :<, Time.at(#{(Time.now + 5 * 86_400).to_i}); end
      end
    RUBY
    in_project(files) do
      status, out, = clock_ahead("--json", "out.json", "--on", "+1d #{hour}:30", "--on", "+9d #{hour}:30", "--", "ruby", "a_test.rb")
      assert_equal 1, status
      assert_match(/1 test passes today and will break:\n\n  ATest#test_date\n(    .*\n)+?    Breaks on .* in [56] days\./, out)
      assert_match(/1 test breaks at another time of day:\n\n  ATest#test_hour\n(    .*\n)+?    Fails at #{hour}:30, but not/, out)
      assert_equal "#{hour}:30", JSON.parse(File.read("out.json"))["findings"].find { |found| found["id"].end_with?("hour") }["time"]
      status, = clock_ahead("exec", "+1d #{hour}:30", "--", "ruby", "-e", "exit Time.now.hour")
      assert_equal hour, status
    end
  end

  def test_a_test_that_fails_on_some_days_only
    files = { "a_test.rb" => %(require "minitest/autorun"\nclass ATest < Minitest::Test\n  def test_day; refute_equal #{(TODAY + 1).wday}, Time.now.wday; end\nend\n) }
    in_project(files) do
      _, out, = clock_ahead("--on", "+1d", "--on", "+2d", "--", "ruby", "a_test.rb")
      assert_includes out, "1 test passes today and will break:"
      assert_includes out, "Breaks on #{(TODAY + 1).strftime("%A %F")}, tomorrow. Passes again on #{(TODAY + 2).strftime("%A %F")}."
    end
  end

  def test_points_at_the_date_in_the_test
    last = TODAY + 4
    files = { "a_test.rb" => <<~RUBY }
      require "date"
      require "minitest/autorun"
      class ATest < Minitest::Test
        def test_sale
          sale_ends = Date.new(#{last.year}, #{last.month}, #{last.day})
          assert_operator Date.today, :<=, sale_ends
        end
      end
    RUBY
    in_project(files) do
      _, out, = clock_ahead("--on", "+20d", "--", "ruby", "a_test.rb")
      assert_includes out, "    Look at line 5: #{last} is the day before.\n"
    end
  end

  private

  def assert_report(out, coupon:, other:, flaky:)
    found, rest = out.split("To see a failure")
    assert_match(/1 test passes today and will break:\n\n  #{Regexp.escape(coupon)}\n(    .*\n)+?    Breaks on #{BREAKS.strftime("%A %F")}, in 13 days\./, found)
    assert_match(/1 test breaks as soon as the clock moves by a day.*\n.*another program's:\n\n  #{Regexp.escape(other)}\n/, found)
    assert_match(/not the same way again.*\n  #{Regexp.escape(flaky)}\n/, rest)
    assert_match(/1 test fails today already and was left out:\n  .*broken\n/, rest)
  end
end
