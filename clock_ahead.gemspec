# frozen_string_literal: true

require_relative "lib/clock_ahead/version"

Gem::Specification.new do |s|
  s.name        = "clock_ahead"
  s.version     = ClockAhead::VERSION
  s.summary     = "Finds the tests that pass today and will break on a later date"
  s.description = <<~DESC
    Some tests have a date in them and start to fail when that day comes, with no change to blame. clock_ahead runs your
    tests with the clock moved ahead, lists the ones that pass today and will fail later, and finds the first day each one
    fails and, where it can, the date in the test that causes it. It also finds tests that fail only at weekends, at the end
    of a month or late in the evening. Every find is checked again, so flaky tests are listed apart. Works with RSpec,
    Minitest, test-unit and Cucumber. Ruby's clock, file times, your test certificates and the clock of MySQL, PostgreSQL
    and SQLite move together, and Timecop and Rails' travel_to keep working. One command, for your computer or a weekly CI
    job: no changes to the app or its Gemfile, no other gems, no system packages. Ruby 2.7 to 4.0 on Linux and macOS.
  DESC
  s.authors     = ["Vikash Agarwal"]
  s.license     = "MIT"
  s.homepage    = "https://github.com/vikashagarwal/clock_ahead"
  s.files       = Dir["lib/**/*.rb", "exe/*", "README.md", "LICENSE.txt", "CHANGELOG.md"]
  s.bindir      = "exe"
  s.executables = ["clock_ahead"]
  s.required_ruby_version = ">= 2.7"
  s.metadata["rubygems_mfa_required"] = "true"
  s.metadata["source_code_uri"] = s.homepage
  s.metadata["bug_tracker_uri"] = "#{s.homepage}/issues"
  s.metadata["documentation_uri"] = "#{s.homepage}#readme"
  s.metadata["changelog_uri"] = "#{s.homepage}/blob/main/CHANGELOG.md"
end
