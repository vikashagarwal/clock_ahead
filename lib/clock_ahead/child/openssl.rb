# frozen_string_literal: true

# Loaded when OpenSSL's Ruby classes appear. A test that makes its own certificate dates it by the moved clock, but
# OpenSSL compares it with the system clock. So a certificate store follows the moved clock from the moment something is
# added to it. A store with only the system's certificates is for real websites, which live on the real clock.
#
# TLS connections need the openssl gem 3.3 for this (Ruby 3.4 has it); older ones use the store's time only in `verify`.
class OpenSSL::X509::Store
  [:add_cert, :add_file, :add_path].each do |name|
    real = :"clock_ahead_real_#{name}"
    alias_method real, name
    define_method(name) do |*args|
      __send__(real, *args).tap { clock_ahead_follow }
    end
  end

  alias_method :clock_ahead_real_set_time, :time=
  # The app has its own idea of the time: leave this store alone.
  def time=(time)
    @clock_ahead = false
    clock_ahead_real_set_time(time)
  end

  alias_method :clock_ahead_real_verify, :verify
  def verify(*args, &block)
    clock_ahead_sync
    clock_ahead_real_verify(*args, &block)
  end

  def clock_ahead_follow
    return if frozen?

    @clock_ahead = true unless defined?(@clock_ahead)
    clock_ahead_sync
  end

  # A store keeps one fixed time, so it is set again before each use.
  def clock_ahead_sync
    clock_ahead_real_set_time(Time.clock_ahead_now) if defined?(@clock_ahead) && @clock_ahead && !frozen?
  end
end

class OpenSSL::SSL::SSLContext
  # With only a ca_file or ca_path, OpenSSL fills a store of its own that Ruby can't reach. Give it one that Ruby can.
  [:ca_file=, :ca_path=].each do |name|
    real = :"clock_ahead_real_#{name}"
    alias_method real, name
    define_method(name) do |path|
      self.cert_store = OpenSSL::X509::Store.new.tap(&:clock_ahead_follow) if path && cert_store.nil?
      __send__(real, path)
    end
  end
end

class OpenSSL::SSL::SSLSocket
  [:connect, :connect_nonblock, :accept, :accept_nonblock].each do |name|
    real = :"clock_ahead_real_#{name}"
    alias_method real, name
    define_method(name) do |*args, **options|
      context.cert_store&.clock_ahead_sync
      __send__(real, *args, **options)
    end
  end
end
