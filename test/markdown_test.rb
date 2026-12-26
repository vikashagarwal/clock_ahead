# frozen_string_literal: true

require "test_helper"

class MarkdownTest < Minitest::Test
  include SampleProjects

  def test_the_report_of_a_run
    in_project("sample_test.rb" => MINITEST) do
      clock_ahead("--markdown", "out.md", "--", "ruby", "sample_test.rb")
      report = File.read("out.md")
      assert_match(/\A## clock_ahead\n\n### 1 test passes today and will break\n\n- \*\*`SampleTest#test_coupon`\*\*  \n  `sample_test\.rb:\d+`  \n  Breaks on /, report)
      assert_match(/^```\nclock_ahead exec \S+ -- ruby sample_test\.rb\n```$/, report)
      assert_includes report, "left out:\n\n- `SampleTest#test_broken`"
      assert_match(/<sub>7 tests checked on #{TODAY} in \d+ runs with clock_ahead /, report)
    end
  end

  def test_text_from_the_tests_can_not_call_anyone
    finding = ClockAhead::Search::Finding.new(id: "a", name: "says `hi` to @someone", error: "```\n#1 <b>`", day: TODAY + 9, seen_on: ClockAhead::Moment.new(TODAY + 9))
    result = ClockAhead::Search::Result.new(today: TODAY, total: 1, already_failing: [], findings: [finding], unconfirmed: [], ignored: 0, not_started: [], runs: 3)
    report = ClockAhead::Markdown.new(result, ["rspec"]).text
    assert_includes report, "- **``says `hi` to @someone``**"
    assert_includes report, "  ```` ``` #1 <b>` ````"
  end
end
