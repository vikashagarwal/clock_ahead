# frozen_string_literal: true

# Loaded when Cucumber::Runtime appears.
load File.join(__dir__, "log.rb")

module ClockAhead
  module Child
    # Listens to Cucumber's events and picks scenarios with a filter, both through its configuration.
    class CucumberRecorder
      def self.id(test_case)
        "#{test_case.location.file}:#{test_case.location.lines.max}"
      end

      def initialize(configuration)
        configuration.on_event(:test_case_finished) { |event| record(event.test_case, event.result) }
        configuration.filters << Filter.new if Log::ONLY
      end

      # With --retry a scenario comes by more than once; the last time counts.
      def record(test_case, result)
        id = CucumberRecorder.id(test_case)
        status = result.passed? ? :passed : (result.failed? ? :failed : :skipped)
        Log.write(id: id, name: test_case.name, status: status, location: id, error: (describe(result.exception) if result.failed?))
      end

      def describe(error)
        error.class.name.to_s.start_with?("RSpec::Expectations", "Minitest::") ? error.message : "#{error.class}: #{error.message}"
      end

      class Filter
        def initialize(receiver = nil)
          @receiver = receiver
        end

        def test_case(test_case)
          test_case.describe_to(@receiver) if Log.wanted?(CucumberRecorder.id(test_case))
          self
        end

        def done
          @receiver.done
          self
        end

        def with_receiver(receiver)
          self.class.new(receiver)
        end
      end
    end
  end
end

class Cucumber::Runtime
  alias_method :clock_ahead_real_run!, :run!
  def run!
    ClockAhead::Child::CucumberRecorder.new(@configuration)
    clock_ahead_real_run!
  end
end

class Cucumber::Configuration
  # Every scenario has to run, or the later ones would look as if they had disappeared.
  def fail_fast?
    false
  end
end
