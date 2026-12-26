# frozen_string_literal: true

# PostgreSQL and SQLite have no clock that can be moved. So the time functions are replaced in the queries on their way
# to the database: now() becomes now() plus the days ahead. The database itself is not changed, which also means that
# column defaults, triggers, views and stored functions stay on the real clock.
module ClockAhead
  module Child
    module SQL
      # A column default or a view that is made during the tests must not get the days added for good.
      DEFINITION = /\b(?:create|alter)\s+\w/i.freeze
      LONGEST = 1_000_000 # Longer queries are data, and not worth the time to search them.

      # Strings, quoted names and comments are left as they are.
      POSTGRES = %r{
        \b[eE]'(?:[^'\\]|\\.|'')*' | '(?:[^']|'')*' | "(?:[^"]|"")*" | \$(?<tag>(?:[a-z_]\w*)?)\$.*?\$\k<tag>\$ | --[^\n]* | /\*.*?\*/ |
        (?<![\w.$]) (?<!\bas\s) (?:
          (?<function>now|transaction_timestamp|statement_timestamp|clock_timestamp)\s*\(\s*\) |
          (?<word>current_timestamp|localtimestamp|current_date|current_time|localtime)\b (?<precision>\s*\(\s*\d\s*\))?
        )
      }mix.freeze
      TYPES = {
        "current_timestamp" => "timestamptz", "localtimestamp" => "timestamp", "current_date" => "date",
        "current_time" => "timetz", "localtime" => "time"
      }.freeze

      SQLITE = %r{
        "(?:[^"]|"")*" | --[^\n]* | /\*.*?\*/ |
        (?<call>\b(?:(?:date|time|datetime|julianday|unixepoch)\(\s*|strftime\(\s*(?:'(?:[^']|'')*'|[^'(),]+)\s*,\s*)'now') (?!\s*,\s*'\+\d+\ seconds') |
        '(?:[^']|'')*'
      }mix.freeze

      module_function

      # A subquery instead of a plain sum, because it keeps the name of the column: SELECT now() still returns "now".
      def postgres(sql)
        move(sql, /now|current_|localtime|_timestamp/i, POSTGRES) do |match|
          function, word = match.values_at(:function, :word)
          next unless function || word

          name = (function || word).downcase
          type = "::#{TYPES[name]}#{match[:precision]}" if word
          "(SELECT (pg_catalog.#{function ? name : "now"}() + interval '#{OFFSET} seconds')#{type} AS \"#{name}\")"
        end
      end

      def sqlite(sql)
        move(sql, /'now'/i, SQLITE) { |match| "#{match[:call]}, '+#{OFFSET} seconds'" if match[:call] }
      end

      def move(sql, quick, pattern)
        return sql unless sql.is_a?(String) && sql.size <= LONGEST && sql.valid_encoding? && sql.encoding.ascii_compatible?
        return sql unless quick.match?(sql)
        # The words may also be in the data, so look again without the strings.
        return sql if DEFINITION.match?(sql) && DEFINITION.match?(sql.gsub(pattern, "''"))

        sql.gsub(pattern) { |text| yield($~) || text }
      end
    end

    module_function

    def follow_postgres
      PG::Connection.class_eval do
        [:exec, :exec_params, :query, :send_query, :send_query_params].flat_map { |name| [name, :"async_#{name}", :"sync_#{name}"] }.each do |name|
          next unless method_defined?(name)

          real = :"clock_ahead_real_#{name}"
          alias_method real, name
          define_method(name) { |sql, *args, &block| __send__(real, SQL.postgres(sql), *args, &block) }
        end

        [:prepare, :async_prepare, :sync_prepare, :send_prepare].each do |name|
          next unless method_defined?(name)

          real = :"clock_ahead_real_#{name}"
          alias_method real, name
          define_method(name) { |statement, sql, *args| __send__(real, statement, SQL.postgres(sql), *args) }
        end
      end
    end

    def follow_sqlite
      SQLite3::Database.class_eval do
        # SQLite looks CURRENT_TIMESTAMP up as a function, and a connection may bring its own. That covers column defaults.
        def clock_ahead_functions
          return if defined?(@clock_ahead_functions)

          @clock_ahead_functions = true
          { "current_timestamp" => "%F %T", "current_date" => "%F", "current_time" => "%T" }.each do |name, format|
            define_function(name) { || Time.clock_ahead_now.utc.strftime(format) }
          end
        rescue SQLite3::Exception
          nil
        end

        if method_defined?(:execute_batch2)
          alias_method :clock_ahead_real_execute_batch2, :execute_batch2
          def execute_batch2(sql, &block)
            clock_ahead_functions
            clock_ahead_real_execute_batch2(SQL.sqlite(sql), &block)
          end
        end
      end
    end

    def follow_sqlite_statements
      SQLite3::Statement.class_eval do
        alias_method :clock_ahead_real_initialize, :initialize
        def initialize(database, sql)
          database.clock_ahead_functions if database.respond_to?(:clock_ahead_functions) && !database.closed?
          clock_ahead_real_initialize(database, SQL.sqlite(sql))
        end
      end
    end
  end
end
