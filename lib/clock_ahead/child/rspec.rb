# frozen_string_literal: true

# Loaded by RSpec 3 through SPEC_OPTS="--require".
require "rspec/core"
load File.join(__dir__, "log.rb")

# rspec-rails loads parts of Minitest for its assertions; those runs are recorded here, not by the Minitest recorder.
ClockAhead::Child.stop_waiting_for("Minitest::Test")

module ClockAhead
  module Child
    class RSpecRecorder
      RSpec::Core::Formatters.register self, :example_passed, :example_failed, :example_pending

      def initialize(_output); end

      def example_passed(notification)
        write(notification.example, :passed)
      end

      def example_pending(notification)
        write(notification.example, :skipped)
      end

      def example_failed(notification)
        error = notification.example.execution_result.exception
        text = error.message.to_s
        text = "#{error.class}: #{text}" unless error.class.name.to_s.start_with?("RSpec::Expectations")
        write(notification.example, :failed, text)
      end

      private

      def write(example, status, error = nil)
        Log.write(id: example.id, name: example.full_description, status: status, location: example.location, error: error)
      end
    end
  end
end

if ClockAhead::Child::Log::ONLY
  RSpec.configure do |config|
    config.define_derived_metadata do |metadata|
      id = "#{metadata[:rerun_file_path]}[#{metadata[:scoped_id]}]"
      metadata[:clock_ahead_only] = true if ClockAhead::Child::Log.wanted?(id)
    end
    config.filter_run_including(clock_ahead_only: true)
  end
end
