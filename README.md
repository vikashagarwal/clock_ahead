# clock_ahead

[![Ruby and database tests](https://github.com/vikashagarwal/clock_ahead/actions/workflows/test.yml/badge.svg?branch=main)](https://github.com/vikashagarwal/clock_ahead/actions/workflows/test.yml?query=branch%3Amain)
[![Gem Version](https://img.shields.io/gem/v/clock_ahead)](https://rubygems.org/gems/clock_ahead)
[![Downloads](https://img.shields.io/gem/dt/clock_ahead)](https://rubygems.org/gems/clock_ahead)
[![Ruby](https://img.shields.io/badge/Ruby-2.7%20to%204.0-CC342D?logo=ruby&logoColor=white)](#install)
[![Rails](https://img.shields.io/badge/Rails-7.0%20to%208.1-D30001?logo=rubyonrails&logoColor=white)](#install)
[![Tests](https://img.shields.io/badge/tests-RSpec%20%7C%20Minitest%20%7C%20test--unit%20%7C%20Cucumber-6E9F18)](#install)
[![Databases](https://img.shields.io/badge/databases-MySQL%20%7C%20MariaDB%20%7C%20PostgreSQL%20%7C%20SQLite-4169E1)](#the-clock-of-the-database)
[![Platforms](https://img.shields.io/badge/platform-macOS%20%7C%20Linux-lightgrey)](#what-it-does-not-do)
[![GitHub stars](https://img.shields.io/github/stars/vikashagarwal/clock_ahead)](https://github.com/vikashagarwal/clock_ahead/stargazers)
[![GitHub forks](https://img.shields.io/github/forks/vikashagarwal/clock_ahead)](https://github.com/vikashagarwal/clock_ahead/forks)
[![Open issues](https://img.shields.io/github/issues/vikashagarwal/clock_ahead)](https://github.com/vikashagarwal/clock_ahead/issues)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE.txt)

Finds the tests that pass today and will break on a later date, and tells you the day.

A test with a fixed date in it is fine until that date comes. Then the build goes red on a Monday morning, with no change
to blame:

```ruby
let(:coupon) { Coupon.new(expires_on: Date.new(2027, 1, 7)) }

it("takes the coupon") { expect(coupon).to be_valid }
```

`clock_ahead` runs your tests with the clock moved ahead, so you find these now. Here it runs on the tests of the
[timecop](https://github.com/travisjeffery/timecop) gem, on 26 December 2026:

```
$ clock_ahead
clock_ahead 0.1.0: bundle exec rake test
Running the whole suite 3 times: today, 2027-01-25, 2027-12-26
2026-12-26  225 tests, 0 failing (today)
2027-01-25  225 tests, 1 failing
2027-12-26  225 tests, 1 failing
Checking 1 suspect again, today and later
Looking for the first failing day: 2026-12-27
Looking for the first failing day: 2027-01-10
Looking for the first failing day: 2027-01-03
Looking for the first failing day: 2027-01-06
Looking for the first failing day: 2027-01-04

1 test passes today and will break:

  TestTimecop#test_date_strptime_with_iso_week_uses_iso_year_of_mocked_date
    test/timecop_test.rb:740
    Date::Error: invalid date
    Breaks on Monday 2027-01-04, in 9 days.

To see a failure with the normal output, or to check a fix:
  clock_ahead exec 2027-01-04 -- bundle exec rake test
```

## Install

```
gem install clock_ahead
```

Your app and its Gemfile stay as they are. It needs Ruby 2.7 or later and one of these: RSpec 3.3 or later, Minitest 5 or 6
(also in Rails with parallel workers), test-unit 3, or Cucumber 5 or later. It uses no other gems and no system packages.

## Use

Run it in the project's folder. It uses `bundle exec rspec`, `bin/rails test`, `bundle exec rake test` or
`bundle exec cucumber`, whichever fits. Put another command after `--`:

```
clock_ahead -- bundle exec rspec spec/models
```

| Option | |
| --- | --- |
| `--on DATE` | A date to try: `+30d`, `+2w`, `+6m`, `+1y` or `2027-01-04`, with a time if you need one: `"+1d 23:30"`. Can be repeated. Default: `+30d` and `+1y`. |
| `--edges` | Also try the days and hours at which date code often goes wrong, see below. |
| `--no-first-day` | Don't look for the first failing day. Fewer runs. |
| `--ignore TEXT` | Leave out tests with this text in their name. Can be repeated. |
| `--no-database` | Leave the clock of MySQL, PostgreSQL and SQLite alone. |
| `--json FILE` | Also write the result as JSON. |
| `--markdown FILE` | Also write the result as Markdown, for a CI summary or an issue. |
| `--verbose` | Show the output of every test run. |

`clock_ahead exec DATE -- command` runs any command on that date with its normal output, for working on a fix.

The exit code is 0 when nothing was found, 1 when a test will break, and 2 when the tests could not be run.

### The date that causes it

When a date in the test explains the day, the report points at it:

```
    Look at line 30: 2026-12-09 is 1 month before.
```

Here the test sets the clock to 9 December, but its data is made with `1.month.ago`, counted from the real day. From
9 January the data is newer than the clock. Without such a date in the file, the report says nothing about it.

### Certain days and hours

Some tests fail only on a Sunday, on the 1st of a month, or late in the evening, and are green again before anyone looks.
`--edges` also tries the next weekend and Monday, the start and end of a month, 1 and 3 January, 29 February, the changes
to and from summer time, and tomorrow at 23:30 and 00:30:

```
1 test breaks at another time of day:

  Invoice knows when it is due
    ./spec/models/invoice_spec.rb:4
    expected `#<Invoice @due_on=Mon, 28 Dec 2026>.due_today?` to be truthy, got false
    Fails at 23:30, but not at the time of day it is now.
```

These are up to 12 more runs of the whole suite, so it is not on by default. The hours are those of the machine's time
zone; `TZ=America/New_York clock_ahead --edges` tries another one.

### Once a week in CI

The whole suite runs once for today and once per date, so a weekly job fits better than every push. For GitHub Actions, next
to your normal test steps:

```yaml
on:
  schedule:
    - cron: "0 5 * * 1"
# ...
      - run: gem install clock_ahead
      - run: clock_ahead --on +30d --markdown "$GITHUB_STEP_SUMMARY"
```

The job fails when a test will break within the next 30 days, and its summary page shows the report. A test you can't change
is left out with `--ignore "part of its name"`. To get an issue instead, write the report to a file and add this step:

```yaml
      - if: failure()
        run: gh issue create --title "Tests that will break soon" --body-file report.md
        env:
          GH_TOKEN: ${{ github.token }} # the job needs `permissions: issues: write`
```

## How it works

1. It runs all tests today, then on each later date. A small file loaded with `RUBYOPT` moves `Time.now`, `Date.today`,
   `Process.clock_gettime`, file times, the check of your own test certificates and the clock of your database. The clock
   keeps running from there, and the time of day stays the same unless you give one.
2. It runs each test that failed only on a later date again, alone: once today and once on that date. If the result is not
   the same, the test is flaky or depends on other tests, and is listed apart.
3. A test that failed at a given time of day runs on that day at the usual time too, to see which of the two matters.
4. It halves the days in between until it has the first failing day, running only those tests.

Timecop and `travel_to` work as usual on top of it.

### The clock of the database

`NOW()`, `CURRENT_TIMESTAMP` and the like have to move too, or every test that compares them with Ruby's clock would fail.
Nothing is changed in the database itself, only in what the tests send to it (gems mysql2, trilogy, pg and sqlite3):

| | How | What stays on the real clock |
| --- | --- | --- |
| MySQL, MariaDB | `SET timestamp` for the connection | `SYSDATE()` |
| PostgreSQL | the time functions in each query get the days added | column defaults, triggers, views, stored functions |
| SQLite | the same, and `CURRENT_TIMESTAMP` moves everywhere | `datetime('now')` in column defaults, triggers and views |

## What it does not do

- **Other clocks do not move**: other programs, a browser, Redis, and the exceptions in the table above. A test that compares
  one of them with Ruby's clock fails as soon as the clock moves. Such tests are listed apart.
- **Real websites are checked on the real clock**: only certificates that your tests add themselves, or load from a file,
  are checked on the moved one. Before Ruby 3.4, TLS connections always use the real clock, unless your Gemfile has the
  openssl gem 3.3 or later.
- **It tries the dates and times you give it.** A test that fails only in between is missed. `--edges` adds the usual ones.
- A test that breaks, recovers and breaks again gets one of its first failing days, not always the very first.
- **The runs are normal test runs**: they use your test database and write what your tests always write, such as the
  coverage report and RSpec's list of failed examples. Run your tests once more if you need those.
- JRuby, TruffleRuby and Windows are not supported.

## Development

```
bundle install
bundle exec rake test
```

`test/database_test.rb` says how to test with MySQL and PostgreSQL; without a server those tests are skipped, and
`BUNDLE_WITHOUT=servers` leaves out their gems.

MIT license.
