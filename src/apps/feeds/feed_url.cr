require "uri"
require "uri/punycode"

module Feeds
  # Feed URL normalization (ADR-0027), applied to every URL before it is looked up or stored.
  module FeedURL
    MAX_SIZE = 2048

    # The normalized URL, or nil when *raw* is not an http(s) URL with a host and no credentials.
    # Path and query keep their case and order; bytes outside printable ASCII are percent-encoded,
    # so every stored URL and key is ASCII.
    def self.normalize(raw : String) : String?
      return if raw.matches?(/[\x00-\x1f\x7f]/)

      uri = URI.parse(raw.strip)
      scheme = uri.scheme.try(&.downcase)
      return unless scheme.in?("http", "https") && uri.user.nil? && uri.password.nil?

      host = uri.host.presence.try(&.downcase.rchop('.')) || return
      host = URI::Punycode.to_ascii(host) unless host.ascii_only?
      port = uri.port
      return unless port.nil? || port.in?(1..65535)
      port = nil if port == (scheme == "https" ? 443 : 80)
      path = encode(uri.path.presence || "/")
      query = uri.query.try { |q| encode(q) }

      url = String.build do |io|
        io << scheme << "://" << host
        io << ':' << port if port
        io << path
        io << '?' << query if query
      end
      url if url.size <= MAX_SIZE
    rescue URI::Error | ArgumentError | OverflowError # a port beyond Int32
      nil
    end

    # The lookup key: the URL without its scheme and without one trailing slash.
    def self.key(url : String) : String
      url.sub(%r{\A[a-z]+://}, "").rchop('/')
    end

    private def self.encode(part : String) : String
      part.gsub(/[^\x21-\x7e]/) { |char| char.to_slice.join { |byte| "%%%02X" % byte } }
    end
  end
end
