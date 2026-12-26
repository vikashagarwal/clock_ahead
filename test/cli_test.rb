# frozen_string_literal: true

require "test_helper"

class CLITest < Minitest::Test
  include SampleProjects

  def test_help_and_version
    assert_equal [0, "#{ClockAhead::VERSION}\n", ""], clock_ahead("--version")
    status, out, = clock_ahead("--help")
    assert_equal 0, status
    assert_includes out, "clock_ahead exec DATE"
  end

  def test_mistakes_are_explained
    {
      %w[--on yesterday -- true] => "I can't read the date",
      %w[--nope] => "invalid option: --nope",
      %w[rspec] => "No spec, test or features folder here",
      %w[rspec -- true] => %(I don't know "rspec". Put the test command after --),
      %w[exec -- true] => "Give one date",
      %w[exec +1d -- no_such_command] => "The command was not found: no_such_command",
      %w[-- no_such_command] => "The command was not found: no_such_command",
      %w[-- echo hello] => "No test results from: echo hello\nhello"
    }.each do |args, message|
      in_project({}) do
        status, _, err = clock_ahead(*args)
        assert_equal 2, status, args.inspect
        assert_includes err, message
      end
    end
  end

  def test_exec_runs_the_command_on_the_date
    in_project({}) do
      day = Date.today + 40
      script = %(File.write("day", Time.now.strftime("%F")); exit 3)
      status, = clock_ahead("exec", "+40d", "--", "ruby", "-e", script)
      assert_equal 3, status
      assert_equal day.to_s, File.read("day")
    end
  end

  def test_works_from_a_folder_with_a_space
    Dir.mktmpdir do |dir|
      copy = File.join(dir, "my gems")
      FileUtils.mkdir(copy)
      FileUtils.cp_r([File.expand_path("../lib", __dir__), File.expand_path("../exe", __dir__)], copy)
      in_project("spec/sample_spec.rb" => RSPEC) do
        out = IO.popen(["ruby", "#{copy}/exe/clock_ahead", "--on", "+20d", "--", "rspec"], err: File::NULL, &:read)
        assert_includes out, "Sample takes the coupon"
      end
    end
  end
end
