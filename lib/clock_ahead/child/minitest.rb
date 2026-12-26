# frozen_string_literal: true

# Loaded when Minitest::Test appears. Works with Minitest 5 and 6, plain, spec style and in Rails (parallel workers
# send their results to the parent process, which reports them here).
load File.join(__dir__, "log.rb")

module ClockAhead
  module Child
    module MinitestRecorder
      def record(result)
        super
        failure = result.failure unless result.skipped?
        if result.respond_to?(:klass)
          class_name = result.klass
          location = result.source_location
        else # Minitest before 5.11 reports the test itself
          class_name = result.class.name
          location = result.method(result.name).source_location if result.respond_to?(result.name)
        end
        id = "#{class_name}##{result.name}"
        Log.write(id: id, name: id, location: location&.join(":"), error: failure && MinitestRecorder.describe(failure),
                  status: result.skipped? ? :skipped : (failure ? :failed : :passed))
      end

      def self.describe(failure)
        failure.respond_to?(:error) && !failure.error.equal?(failure) ? failure.message.lines.first : failure.message
      end
    end

    module MinitestFilter
      def runnable_methods
        super.select { |method| Log.wanted?("#{name}##{method}") }
      end
    end
  end
end

Minitest::CompositeReporter.prepend(ClockAhead::Child::MinitestRecorder)
Minitest::Test.singleton_class.prepend(ClockAhead::Child::MinitestFilter)
