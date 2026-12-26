# frozen_string_literal: true

# Loaded when mysql2 or Trilogy appears. MySQL and MariaDB have a clock per connection: SET timestamp moves NOW(),
# CURRENT_TIMESTAMP and the like for this connection only, in column defaults and triggers too. It stands still after
# that, so it is set again before every statement that may ask for the time, and at least once a second.
module ClockAhead
  module Child
    module MySQL
      ASKS_FOR_THE_TIME = %r{(?:\A|\*/|;)\s*(?:insert|update|replace|call|load)\b|\bnow\s*\(|current_|local_?time|curdate|curtime|\butc_|unix_timestamp}i.freeze
      # These ask about the statement before them. Nothing may come in between.
      ABOUT_THE_LAST = /row_count|found_rows|\bshow\s+(?:count|warnings|errors)|get\s+(?:current\s+)?diagnostics/i.freeze

      private

      def clock_ahead_sync(sql)
        sql = sql.to_s.b
        now = Time.clock_ahead_now
        @clock_ahead_second = nil unless defined?(@clock_ahead_second)
        return if ABOUT_THE_LAST.match?(sql) || (@clock_ahead_second == now.to_i && !ASKS_FOR_THE_TIME.match?(sql))

        clock_ahead_real_query("SET timestamp = #{now.to_i}.#{now.strftime("%6N")}")
        @clock_ahead_second = now.to_i
      rescue clock_ahead_error
        nil # A lost connection or a server that refuses: the statement itself will say so, or run on the real clock.
      end
    end

    module_function

    def follow_mysql2
      Mysql2::Client.class_eval do
        include MySQL
        alias_method :clock_ahead_real_query, :query
        alias_method :clock_ahead_real_prepare, :prepare

        def query(sql, *options)
          clock_ahead_sync(sql)
          clock_ahead_real_query(sql, *options)
        end

        def prepare(sql)
          client = self
          clock_ahead_real_prepare(sql).tap do |statement|
            statement.instance_variable_set(:@clock_ahead_sync, -> { client.__send__(:clock_ahead_sync, sql) })
          end
        end

        private

        def clock_ahead_error
          Mysql2::Error
        end
      end
    end

    def follow_mysql2_statements
      Mysql2::Statement.class_eval do
        alias_method :clock_ahead_real_execute, :execute

        def execute(*args, **options)
          @clock_ahead_sync.call if defined?(@clock_ahead_sync)
          clock_ahead_real_execute(*args, **options)
        end
      end
    end

    def follow_trilogy
      Trilogy.class_eval do
        include MySQL
        # Trilogy wraps its methods in a lock with a prepended module. The real method is the one below that.
        real = instance_method(:query)
        real = real.super_method until real.owner.equal?(self)
        define_method(:clock_ahead_real_query, real)

        def query(sql)
          clock_ahead_sync(sql)
          clock_ahead_real_query(sql)
        end

        private

        def clock_ahead_error
          Trilogy::Error
        end
      end
    end
  end
end
