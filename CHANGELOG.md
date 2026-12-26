# Changelog

## 0.1.0 (2026-12-26)

First version.

- Runs an RSpec 3.3+, Minitest 5/6, test-unit 3 or Cucumber 5+ suite today and on later dates, and lists the tests that
  pass today and fail then.
- Checks each of those tests again, so that flaky tests are listed apart.
- Finds the first day each test fails, and points at the date in the test that explains it.
- Tries a time of day too: `--on "+1d 23:30"`. A test that fails only at that hour is listed as such.
- `--edges` also tries weekends, the start and end of a month, New Year, leap day, changes to or from summer time, late
  evening and just after midnight.
- Moves the clock of MySQL, MariaDB, PostgreSQL and SQLite along with Ruby's. `--no-database` turns that off.
- `clock_ahead exec DATE -- command` runs any command on a later date.
- `--ignore TEXT` leaves out tests you know about. `--json FILE` and `--markdown FILE` write the result for other programs
  and for CI.
