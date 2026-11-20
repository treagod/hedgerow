require "socket"

module Accounts
  # The client address behind trusted proxies (ADR-0017).
  module ClientIP
    # 1. A peer outside *trusted* is the client; `X-Forwarded-For` is ignored.
    # 2. Otherwise walk `X-Forwarded-For` from the right, skipping trusted entries; the first
    #    other entry is the client.
    # 3. An unparsable entry, or running out of entries, gives the peer. The leftmost entry is never
    #    a fallback, and a private or loopback peer is not trusted for being one.
    def self.resolve(peer : String?, forwarded_for : String?, trusted : Array(String)) : String?
      return peer unless peer && trusted?(peer, trusted)

      forwarded_for.to_s.split(',').reverse_each do |entry|
        address = parse(entry.strip) || return peer
        return Socket::IPAddress.new(entry.strip, 0).address unless trusted?(address, trusted)
      end
      peer
    end

    def self.trusted?(address : String, trusted : Array(String)) : Bool
      ip = parse(address) || return false
      trusted?(ip, trusted)
    end

    private def self.trusted?(ip : Bytes, trusted : Array(String)) : Bool
      trusted.any? { |entry| contains?(entry, ip) }
    end

    # "10.0.0.1" or "172.16.0.0/12" (IPv4 or IPv6) contains *ip*.
    private def self.contains?(entry : String, ip : Bytes) : Bool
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

    # 4 bytes for IPv4, 16 for IPv6, nil for anything else.
    private def self.parse(address : String) : Bytes?
      if v4 = Socket::IPAddress.parse_v4_fields?(address)
        Bytes.new(4) { |i| v4[i] }
      elsif v6 = Socket::IPAddress.parse_v6_fields?(address)
        Bytes.new(16) { |i| (v6[i // 2] >> (i.even? ? 8 : 0)).to_u8! }
      end
    end
  end
end
