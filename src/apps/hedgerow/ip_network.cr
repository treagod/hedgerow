require "socket"

module Hedgerow
  # IP addresses as bytes and "address or CIDR" matching, for trusted proxies (ADR-0017) and the
  # SSRF guard (ADR-0009).
  module IPNetwork
    # 4 bytes for IPv4, 16 for IPv6, nil for anything else. Strict notation only.
    def self.parse(address : String) : Bytes?
      if v4 = Socket::IPAddress.parse_v4_fields?(address)
        Bytes.new(4) { |i| v4[i] }
      elsif v6 = Socket::IPAddress.parse_v6_fields?(address)
        Bytes.new(16) { |i| (v6[i // 2] >> (i.even? ? 8 : 0)).to_u8! }
      end
    end

    # "10.0.0.1" or "172.16.0.0/12" (IPv4 or IPv6) contains *ip*. A malformed entry contains nothing.
    def self.contains?(entry : String, ip : Bytes) : Bool
      network, separator, bits = entry.strip.partition('/')
      net = parse(network) || return false
      return false unless net.size == ip.size
      return false if !separator.empty? && !bits.matches?(/\A[0-9]+\z/)

      prefix = separator.empty? ? net.size * 8 : (bits.to_i? || return false)
      return false unless (0..net.size * 8).includes?(prefix)

      full, rest = prefix.divmod(8)
      return false unless net[0, full] == ip[0, full]
      return true if rest == 0

      mask = 0xFF_u8 << (8 - rest)
      net[full] & mask == ip[full] & mask
    end
  end
end
