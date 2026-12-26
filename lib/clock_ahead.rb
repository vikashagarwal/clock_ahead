# frozen_string_literal: true

require_relative "clock_ahead/version"

module ClockAhead
  # Something the user can fix: a wrong option, or a test command that does not work.
  Error = Class.new(StandardError)
end

require_relative "clock_ahead/dates"
require_relative "clock_ahead/clue"
require_relative "clock_ahead/suite"
require_relative "clock_ahead/search"
require_relative "clock_ahead/report"
require_relative "clock_ahead/markdown"
require_relative "clock_ahead/cli"
