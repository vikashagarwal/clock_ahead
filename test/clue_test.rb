# frozen_string_literal: true

require "test_helper"

class ClueTest < Minitest::Test
  include SampleProjects

  DAY = Date.new(2027, 1, 9)

  def test_relations
    {
      "2027-01-09" => "that day", "2027-01-08" => "the day before", "2026-12-09" => "1 month before",
      "2025-01-09" => "2 years before", "2027-04-09" => "3 months after"
    }.each do |date, relation|
      clue = find(%(  it "is dated" do\n    travel_to Time.utc(#{date.split("-").map(&:to_i).join(", ")}, 9)\n  end\n), 1)
      assert_equal [2, date, relation], [clue.line, clue.date.to_s, clue.relation]
      assert_equal relation, find(%(  it("is dated") { expect("#{date}").to be }\n), 1).relation
    end
  end

  def test_outside_the_test_only_an_exact_date_counts
    text = %(  let(:ends) { Date.new(%s) }\n\n  it "ends" do\n    expect(ends).to be\n  end\n)
    assert_equal 1, find(format(text, "2027, 1, 8"), 3).line
    assert_nil find(format(text, "2026, 12, 9"), 3)
  end

  def test_says_nothing_without_a_reason
    assert_nil find(%(  it "is dated" do\n    # since 2027-01-09\n    travel_to "2026-11-23"\n  end\n), 1)
    assert_nil find("2027-13-45 2027-02-30\n", 1)
    assert_nil ClockAhead::Clue.find("no/such/file.rb:3", DAY)
    assert_nil ClockAhead::Clue.find(nil, DAY)
    assert_nil ClockAhead::Clue.find("#{__FILE__}:99999", DAY)
  end

  private

  def find(text, line)
    in_project("a_spec.rb" => text) { ClockAhead::Clue.find("./a_spec.rb:#{line}", DAY) }
  end
end
