# frozen_string_literal: true

module ClockAhead
  module Child
    # Writes one line per finished test. Marshal, because JSON is a gem the app may pin to another version.
    # The file is opened once, before any test can stub File, and forked workers share it.
    module Log
      FILE = File.open(ENV.fetch("CLOCK_AHEAD_LOG"), "ab").tap { |file| file.sync = true }
      ONLY = ENV["CLOCK_AHEAD_ONLY"] && Marshal.load(File.binread(ENV["CLOCK_AHEAD_ONLY"])).to_h { |id| [id, true] }

      module_function

      def write(id:, name:, status:, location: nil, error: nil)
        result = { id: id, name: name, status: status, location: location, error: error && summary(error) }
        line = [Marshal.dump(result)].pack("m0")
        FILE.write("#{line}\n")
      end

      def wanted?(id)
        ONLY.nil? || ONLY.key?(id)
      end

      def summary(text)
        text.to_s.dup.force_encoding(Encoding::UTF_8).scrub("?").gsub(/\e\[[\d;]*m/, "").strip.gsub(/\s+/, " ")[0, 300]
      end
    end
  end
end
