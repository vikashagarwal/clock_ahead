# frozen_string_literal: true

require "test_helper"
require "open3"
require "openssl"

# Each test runs a few lines of Ruby in a process of its own, with the clock moved.
class ClockTest < Minitest::Test
  CLOCK = File.expand_path("../lib/clock_ahead/child/clock.rb", __dir__)
  TARGET = Date.new(Date.today.year + 2, 7, 14)

  def test_moves_every_way_to_ask_for_the_time
    assert_equal [TARGET.to_s] * 7, moved(<<~RUBY)
      require "date"
      puts Time.now.strftime("%F"), Time.new.strftime("%F"), Class.new(Time).now.strftime("%F"), Date.today, DateTime.now.strftime("%F")
      puts Time.at(Process.clock_gettime(Process::CLOCK_REALTIME)).strftime("%F")
      puts Time.at(Process.clock_gettime(Process::CLOCK_REALTIME, :nanosecond) / 10**9).strftime("%F")
    RUBY
  end

  def test_leaves_given_times_and_the_stopwatch_alone
    assert_equal ["2020-01-02", "1970-01-01", "true", "true"], moved(<<~RUBY)
      puts Time.new(2020, 1, 2).strftime("%F"), Time.at(0).utc.strftime("%F")
      puts (Process.clock_gettime(Process::CLOCK_MONOTONIC) - Process.clock_ahead_real_clock_gettime(Process::CLOCK_MONOTONIC)).abs < 1
      puts (Time.now - Time.now).abs < 1
    RUBY
  end

  def test_file_times_move_with_the_clock
    assert_equal %w[true true true 1970-01-01 2020-01-02], moved(<<~RUBY)
      require "tempfile"
      Tempfile.create("x") do |file|
        puts [File.mtime(file.path), file.mtime, File.stat(file.path).mtime].map { |time| (Time.now - time).abs < 60 }
        [Time.at(0), Time.new(2020, 1, 2)].each do |time|
          File.utime(time, time, file.path)
          puts File.mtime(file.path).strftime("%F")
        end
      end
    RUBY
  end

  def test_fills_partial_dates_from_the_moved_date
    monday = TARGET - (TARGET.wday - 1)
    assert_equal [monday, Date.new(TARGET.year, 12, 25), Date.new(TARGET.year, 7, 3), Date.commercial(TARGET.year, 9), TARGET].map(&:to_s), moved(<<~RUBY)
      require "date"
      puts Date.parse("Monday"), Date.strptime("12-25", "%m-%d"), Date.parse("3rd"), Date.strptime("9", "%V")
      puts DateTime.parse("10:30").to_date
    RUBY
  end

  def test_timecop_and_travel_to_still_work
    assert_equal %w[2008-10-10 2008-10-10 2008-10-10] * 2 + [TARGET.to_s] * 3, moved(<<~RUBY)
      require "bundler/setup"
      require "timecop"
      require "active_support"
      require "active_support/time"
      require "active_support/testing/time_helpers"
      include ActiveSupport::Testing::TimeHelpers
      def after_teardown; end
      show = proc { puts Time.now.strftime("%F"), Time.new.strftime("%F"), Date.today }
      Timecop.freeze(Time.local(2008, 10, 10), &show)
      travel_to(Time.local(2008, 10, 10), &show)
      show.call
    RUBY
  end

  CERTIFICATES = <<~RUBY
    require "openssl"
    require "socket"
    require "tempfile"
    KEY = OpenSSL::PKey::EC.generate("prime256v1")
    def certificate(from, to)
      OpenSSL::X509::Certificate.new.tap do |cert|
        cert.version, cert.serial, cert.public_key = 2, 1, KEY
        cert.subject = cert.issuer = OpenSSL::X509::Name.parse("CN=test")
        cert.not_before, cert.not_after = from, to
        cert.sign(KEY, "SHA256")
      end
    end
    FRESH = certificate(Time.now, Time.now + 3600)
    OLD = certificate(Time.now - 2 * 365 * 86_400, Time.now - 86_400) # valid today, on the real clock
    def store(*certs)
      OpenSSL::X509::Store.new.tap { |store| certs.each { |cert| store.add_cert(cert) } }
    end
  RUBY

  def test_own_certificates_are_checked_on_the_moved_clock
    assert_equal ["true", "false certificate has expired", "true"], moved(<<~RUBY)
      #{CERTIFICATES}
      puts store(FRESH).verify(FRESH)
      old = store(OLD)
      puts [old.verify(OLD), old.error_string].join(" ")
      old.time = Time.now - 10 * 86_400
      puts old.verify(OLD)
    RUBY
  end

  def test_tls_connections_with_own_certificates
    skip "needs the openssl gem 3.3" if Gem::Version.new(OpenSSL::VERSION) < Gem::Version.new("3.3")
    assert_equal ["store ok", "file ok", "store certificate verify failed", "file certificate verify failed"], moved(<<~RUBY)
      #{CERTIFICATES}
      [FRESH, OLD].each do |cert|
        Tempfile.create("ca") do |file|
          File.write(file.path, cert.to_pem)
          { "store" => { cert_store: store(cert) }, "file" => { ca_file: file.path } }.each do |name, trust|
            listener = TCPServer.new("127.0.0.1", 0)
            server = OpenSSL::SSL::SSLContext.new
            server.cert, server.key = cert, KEY
            thread = Thread.new { OpenSSL::SSL::SSLSocket.new(listener.accept, server).accept rescue nil }
            client = OpenSSL::SSL::SSLContext.new
            client.set_params(trust.merge(verify_hostname: false))
            begin
              OpenSSL::SSL::SSLSocket.new(TCPSocket.new("127.0.0.1", listener.addr[1]), client).connect
              puts "\#{name} ok"
            rescue OpenSSL::SSL::SSLError => error
              puts "\#{name} \#{error.message[/certificate verify failed/]}"
            end
            thread.join
          end
        end
      end
    RUBY
  end

  def test_the_systems_certificates_stay_on_the_real_clock
    assert_equal ["true"], moved(<<~RUBY)
      #{CERTIFICATES}
      system = OpenSSL::X509::Store.new
      system.clock_ahead_real_add_cert(OLD) # what set_default_paths does, without the check for an own certificate
      puts system.verify(OLD)
    RUBY
  end

  # A gem loaded before Bundler starts would clash with the version in the app's Gemfile.
  def test_loads_no_library
    loaded = "puts $LOADED_FEATURES.map { |path| File.basename(path) }.sort"
    without, = Open3.capture2e({ "RUBYOPT" => nil }, "ruby", stdin_data: loaded)
    with, = Open3.capture2e({ "RUBYOPT" => "-r#{CLOCK}" }, "ruby", stdin_data: loaded)
    assert_equal ["clock.rb"], with.lines(chomp: true) - without.lines(chomp: true)
  end

  private

  def moved(script)
    offset = ClockAhead::Dates.offset(ClockAhead::Moment.new(TARGET))
    output, status = Open3.capture2e({ "CLOCK_AHEAD_OFFSET" => offset.to_s }, "ruby", "-w", "-r#{CLOCK}", stdin_data: script)
    assert status.success?, output
    output.lines(chomp: true).reject { |line| line.include?("/gems/") && line.include?("warning:") }
  end
end
