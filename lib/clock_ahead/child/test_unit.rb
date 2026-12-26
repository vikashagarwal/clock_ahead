# frozen_string_literal: true

# Loaded when Test::Unit::TestCase appears.
load File.join(__dir__, "log.rb")

class Test::Unit::TestCase
  alias_method :clock_ahead_real_run, :run
  def run(*args, &block)
    test = "#{self.class.name}##{name.delete_suffix("(#{self.class.name})")}"
    return unless ClockAhead::Child::Log.wanted?(test)

    @clock_ahead_error = nil
    clock_ahead_real_run(*args, &block)
    status, error = clock_ahead_result
    location = method(method_name).source_location if respond_to?(method_name)
    ClockAhead::Child::Log.write(id: test, name: test, status: status, location: location&.join(":"), error: error)
  end

  private

  # Every exception of a test comes by here: a failed assertion, an error, and also omit and pend.
  if private_method_defined?(:handle_exception)
    alias_method :clock_ahead_real_handle_exception, :handle_exception
    def handle_exception(exception)
      @clock_ahead_error ||= exception
      clock_ahead_real_handle_exception(exception)
    end
  end

  def clock_ahead_result
    case error = @clock_ahead_error
    when nil then passed? ? :passed : :failed
    when Test::Unit::OmittedError, Test::Unit::PendedError then :skipped
    when Test::Unit::AssertionFailedError then [:failed, error.message]
    else [:failed, "#{error.class}: #{error.message}"]
    end
  end
end
