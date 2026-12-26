# frozen_string_literal: true

require "test_helper"

# SQLite always runs. The servers run when their address is given:
#   CLOCK_AHEAD_TEST_MYSQL=host CLOCK_AHEAD_TEST_POSTGRES=host (user root or postgres, password "test")
class DatabaseTest < Minitest::Test
  DAY = Date.today + 40

  def test_sqlite
    out = moved(<<~RUBY)
      require "sqlite3"
      db = SQLite3::Database.new(":memory:")
      db.execute("CREATE TABLE t (id int, at text DEFAULT CURRENT_TIMESTAMP)")
      db.execute("INSERT INTO t (id) VALUES (1)")
      db.execute("INSERT INTO t VALUES (?, CURRENT_TIMESTAMP)", [2])
      db.execute_batch("INSERT INTO t VALUES (3, datetime('now')); INSERT INTO t VALUES (4, date('now', '+1 day', '-1 day'))")
      db.execute("CREATE TRIGGER copy AFTER INSERT ON t WHEN new.id = 5 BEGIN INSERT INTO t VALUES (6, CURRENT_TIMESTAMP); END")
      db.execute("INSERT INTO t (id) VALUES (5)")
      db.execute("CREATE VIEW v AS SELECT CURRENT_DATE AS at")
      puts db.execute("SELECT at FROM v"), db.execute("SELECT at FROM t"), db.execute("SELECT CURRENT_DATE, strftime('%Y-%m-%d', 'now'), date('now')")
      puts SQLite3::Database.new(":memory:") { |inner| puts inner.get_first_value("SELECT CURRENT_TIMESTAMP") }.closed?
    RUBY
    assert_equal ["true"], out.pop(1)
    assert_equal [DAY.to_s] * 11, out.map { |line| line[0, 10] }
  end

  def test_the_database_can_stay_on_the_real_clock
    out = moved(<<~RUBY, "CLOCK_AHEAD_DATABASE" => "0")
      require "sqlite3"
      puts SQLite3::Database.new(":memory:").execute("SELECT date('now'), CURRENT_DATE")
    RUBY
    assert_equal [Time.now.utc.to_date.to_s] * 2, out
  end

  MYSQL = <<~RUBY
    query = ->(sql) { client.query(sql).to_a }
    query.("CREATE TEMPORARY TABLE t (id int, at datetime(6) DEFAULT CURRENT_TIMESTAMP(6))")
    query.("INSERT INTO t (id) VALUES (1)")
    puts query.("SELECT DATE(at), CURRENT_DATE, DATE(NOW()), DATE(FROM_UNIXTIME(UNIX_TIMESTAMP())) FROM t").first.then { |row| row.respond_to?(:values) ? row.values : row }
    before = Time.now
    now = query.("SELECT UNIX_TIMESTAMP(NOW(6)) AS now").first
    now = (now.respond_to?(:values) ? now.values : now).first
    puts now.to_f.between?(before.to_f - 0.001, Time.now.to_f + 0.001)
    query.("INSERT INTO t (id) VALUES (2), (3)")
    sleep 1.1
    counted = query.("SELECT ROW_COUNT()").first
    puts (counted.respond_to?(:values) ? counted.values : counted).first
  RUBY

  def test_mysql2
    out = moved(<<~RUBY)
      require "mysql2"
      client = Mysql2::Client.new(host: "#{server("MYSQL")}", username: "root", password: "test")
      client.query("CREATE DATABASE IF NOT EXISTS clock_ahead")
      client.query("USE clock_ahead")
      #{MYSQL}
      puts client.prepare("SELECT CURRENT_DATE AS d WHERE 1 = ?").execute(1).first["d"], client.query("SELECT CURRENT_DATE", as: :array).first
    RUBY
    assert_equal [DAY.to_s] * 4 + %w[true 2] + [DAY.to_s] * 2, out
  end

  def test_trilogy
    out = moved(<<~RUBY)
      require "trilogy"
      client = Trilogy.new(host: "#{server("MYSQL")}", username: "root", password: "test", ssl: true, ssl_mode: Trilogy::SSL_PREFERRED_NOVERIFY)
      client.query("CREATE DATABASE IF NOT EXISTS clock_ahead")
      client.query("USE clock_ahead")
      #{MYSQL}
    RUBY
    assert_equal [DAY.to_s] * 4 + %w[true 2], out
  end

  def test_postgres
    out = moved(<<~RUBY)
      require "pg"
      db = PG.connect(host: "#{server("POSTGRES")}", user: "postgres", password: "test")
      db.exec("CREATE TEMPORARY TABLE t (id int, at timestamptz)")
      db.exec_params("INSERT INTO t VALUES ($1, now()), (2, CURRENT_TIMESTAMP)", [1])
      db.prepare("add", "INSERT INTO t VALUES ($1, clock_timestamp()) RETURNING at")
      db.exec_prepared("add", [3])
      db.send_query("INSERT INTO t VALUES (4, LOCALTIMESTAMP)")
      db.get_last_result
      puts db.exec("SELECT at FROM t WHERE at > now() - interval '1 day' AND at <= now() ORDER BY id").column_values(0)
      row = db.exec("SELECT now(), CURRENT_DATE, now()::date AS day, CURRENT_TIMESTAMP AT TIME ZONE 'UTC' AS utc").first
      puts row.keys.join(" "), row.values
      puts db.exec("SELECT count(*) FROM t WHERE at < CURRENT_DATE + 1 GROUP BY CURRENT_DATE").getvalue(0, 0)
      db.exec("CREATE TEMPORARY TABLE d (id int, at timestamptz DEFAULT now())")
      puts db.exec("SELECT pg_get_expr(adbin, adrelid) FROM pg_attrdef WHERE adrelid = 'd'::regclass").getvalue(0, 0)
    RUBY
    assert_equal ["4", "now()"], out.pop(2)
    assert_equal "now current_date day utc", out.delete_at(4)
    assert_equal [DAY.to_s] * 8, out.map { |line| line[0, 10] }
  end

  private

  def server(name)
    ENV["CLOCK_AHEAD_TEST_#{name}"] || skip("no server given for #{name}")
  end

  # The lines a script prints with the clock moved to DAY, everything in UTC.
  def moved(script, env = {})
    offset = ClockAhead::Dates.offset(ClockAhead::Moment.new(DAY, "12:00"), now: Time.now.utc.then { |now| Time.local(now.year, now.month, now.day, now.hour, now.min, now.sec) })
    env = { "TZ" => "UTC", "PGOPTIONS" => "-c timezone=UTC", "CLOCK_AHEAD_OFFSET" => offset.to_s,
            "RUBYOPT" => "-r#{File.expand_path("../lib/clock_ahead/child/clock.rb", __dir__)}" }.merge(env)
    out, status = Open3.capture2e(env, "ruby", "-e", script)
    assert_predicate status, :success?, out
    out.lines(chomp: true)
  end
end
