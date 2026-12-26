# frozen_string_literal: true

require "test_helper"

# Minitest and RSpec are tested in search_test.rb.
class FrameworksTest < Minitest::Test
  include SampleProjects

  BREAKS = (LAST_GOOD_DAY + 1).to_s

  def test_test_unit
    in_project("sample_test.rb" => TEST_UNIT) do
      found, out = search("ruby", "sample_test.rb")
      assert_equal({ "SampleTest#test_coupon" => BREAKS, "SampleTest#test_data[two]" => BREAKS, "SampleTest#test_other_clock" => tomorrow }, found)
      assert_match(/sample_test\.rb:\d+/, out)
      assert_match(/not the same way again.*\n  SampleTest#test_flaky\n/, out)
      assert_match(/1 test fails today already and was left out:\n  SampleTest#test_broken\n/, out)
      assert_includes out, "coupon expired"
    end
  end

  def test_cucumber
    files = { "features/sample.feature" => FEATURE, "features/steps.rb" => STEPS }
    in_project(files) do
      found, out = search("cucumber", "--publish-quiet", "--fail-fast")
      assert_equal({ "features/sample.feature:5" => BREAKS, "features/sample.feature:22" => BREAKS, "features/sample.feature:8" => tomorrow }, found)
      assert_match(/  takes the coupon\n    features\/sample\.feature:5\n    RuntimeError: coupon expired\n/, out)
      assert_match(/not the same way again.*\n  is flaky\n/, out)
      assert_match(/1 test fails today already and was left out:\n  is broken\n/, out)
    end
  end

  private

  def tomorrow
    (TODAY + 1).to_s
  end

  # { id => first failing day } and the report
  def search(*command)
    status, out, err = clock_ahead("--json", "out.json", "--on", "+30d", "--", *command)
    assert_equal 1, status, err
    [JSON.parse(File.read("out.json"))["findings"].to_h { |finding| finding.values_at("id", "day") }, out]
  end
end
