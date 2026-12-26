# frozen_string_literal: true

require "test_helper"

# The databases themselves are tested in database_test.rb; this is about which parts of a query change.
class SQLTest < Minitest::Test
  def test_postgres
    now = "(SELECT (pg_catalog.now() + interval '86400 seconds') AS \"now\")"
    {
      "SELECT now()" => "SELECT #{now}",
      "SELECT NOW( ) - interval '1 day', 'now()', \"now\"" => "SELECT #{now} - interval '1 day', 'now()', \"now\"",
      "SELECT 'it''s now()', now()" => "SELECT 'it''s now()', #{now}",
      "SELECT E'it\\'s now()', now()" => "SELECT E'it\\'s now()', #{now}",
      "SELECT $$ now() $$, $a$ now() $$ $a$, $1, now()" => "SELECT $$ now() $$, $a$ now() $$ $a$, $1, #{now}",
      "INSERT INTO t VALUES ('Create a list', now())" => "INSERT INTO t VALUES ('Create a list', #{now})",
      "SELECT 1 -- now()\n, now() /* now() */" => "SELECT 1 -- now()\n, #{now} /* now() */",
      "SELECT CURRENT_DATE" => "SELECT (SELECT (pg_catalog.now() + interval '86400 seconds')::date AS \"current_date\")",
      "SELECT CURRENT_TIMESTAMP(3)" => "SELECT (SELECT (pg_catalog.now() + interval '86400 seconds')::timestamptz(3) AS \"current_timestamp\")",
      "SELECT clock_timestamp()" => "SELECT (SELECT (pg_catalog.clock_timestamp() + interval '86400 seconds') AS \"clock_timestamp\")"
    }.each do |query, moved|
      assert_equal moved, sql(:postgres, query)
      assert_equal moved, sql(:postgres, moved), "changed twice"
    end
  end

  def test_postgres_leaves_the_rest_alone
    [
      "SELECT 1", "SELECT known(), t.current_date, x AS current_date FROM t", "SELECT my_schema.now()", "SELECT snow()",
      "CREATE TABLE t (at timestamp DEFAULT now())", "BEGIN; ALTER TABLE t ALTER c SET DEFAULT CURRENT_TIMESTAMP", "SELECT now() \xff",
      "SELECT now(), '#{"x" * 1_000_000}'", nil
    ].each { |query| query ? assert_equal(query, sql(:postgres, query)) : assert_nil(sql(:postgres, query)) }
  end

  def test_sqlite
    {
      "SELECT datetime('now')" => "SELECT datetime('now', '+86400 seconds')",
      "SELECT DATE( 'NOW', '-1 day'), 'now'" => "SELECT DATE( 'NOW', '+86400 seconds', '-1 day'), 'now'",
      "SELECT strftime('%Y ''%m', 'now'), strftime(?, 'now')" => "SELECT strftime('%Y ''%m', 'now', '+86400 seconds'), strftime(?, 'now', '+86400 seconds')",
      "INSERT INTO t VALUES (1, 'now', 'date(''now'')')" => "INSERT INTO t VALUES (1, 'now', 'date(''now'')')",
      "CREATE TABLE t (at text DEFAULT (datetime('now')))" => "CREATE TABLE t (at text DEFAULT (datetime('now')))"
    }.each do |query, moved|
      assert_equal moved, sql(:sqlite, query)
      assert_equal moved, sql(:sqlite, moved), "changed twice"
    end
  end

  private

  # Loaded in a module of its own, with a day as the offset, so that nothing here touches this process.
  def sql(database, query)
    @child ||= Module.new.tap do |sandbox|
      sandbox.const_set(:OFFSET, 86_400)
      code = File.read(File.expand_path("../lib/clock_ahead/child/sql.rb", __dir__))
      sandbox.module_eval(code[/^    module SQL$.*?^    end$/m])
    end
    @child::SQL.public_send(database, query)
  end
end
