module Fetching
  # Phase 1.0 stub for the test loopback exception (ADR-0009, ADR-0020).
  # The full SSRF-guarded HTTP client is implemented in Phase 1.2.
  module SafeHTTP
    @@allowed_loopback_port : Int32? = nil

    def self.allow_loopback_for_specs!(port : Int32, env : Marten::Conf::Env = Marten.env) : Nil
      unless env.test?
        raise "Fetching::SafeHTTP.allow_loopback_for_specs! may only be called in the test environment"
      end
      unless (1..65535).includes?(port)
        raise ArgumentError.new("Invalid loopback port: #{port}")
      end

      @@allowed_loopback_port = port
    end

    def self.allowed_loopback_port : Int32?
      @@allowed_loopback_port
    end

    def self.reset_loopback_for_specs! : Nil
      @@allowed_loopback_port = nil
    end
  end
end
