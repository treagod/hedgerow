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
      trusted.any? { |entry| Hedgerow::IPNetwork.contains?(entry, ip) }
    end

    private def self.parse(address : String) : Bytes?
      Hedgerow::IPNetwork.parse(address)
    end
  end
end
