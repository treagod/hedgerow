require "http/client"
require "openssl"
require "socket"
require "uri"

module Fetching
  # The only way Hedgerow makes an outbound request (ADR-0009, limits from ADR-0008).
  #
  # Every hop, the first URL and each redirect, is checked on its own: http(s) only, no
  # credentials, every resolved address allowed. The socket is opened to the checked address and
  # the request is written on it directly, so there is no second DNS lookup. One deadline,
  # a point in time the caller passes, covers DNS, connect, TLS, every hop and the body, and can be
  # shared between calls.
  module SafeHTTP
    FEED_BYTES      = 5 * 1024 * 1024
    IMAGE_BYTES     = 10 * 1024 * 1024
    MAX_REDIRECTS   = 5
    CONNECT_TIMEOUT = 10.seconds
    READ_TIMEOUT    = 20.seconds
    REDIRECTS       = {301, 302, 303, 307, 308}

    # Refused whatever HEDGEROW_ALLOWED_PRIVATE_NETWORKS lists. 64:ff9b:1::/48 is local-use NAT64
    # (RFC 8215): where the IPv4 address sits depends on the deployment's prefix, so it cannot be
    # checked and is refused as a whole.
    ALWAYS_BLOCKED = %w(0.0.0.0/8 127.0.0.0/8 169.254.0.0/16 100.100.100.200 ::/128 ::1/128 fe80::/10 fd00:ec2::254
      64:ff9b:1::/48)
    NOT_PUBLIC_V4  = %w(0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.0.0.0/24
      192.0.2.0/24 192.168.0.0/16 198.18.0.0/15 198.51.100.0/24 203.0.113.0/24 224.0.0.0/4 240.0.0.0/4)
    # IPv6 is public only inside 2000::/3, and not in its documentation and benchmarking ranges.
    NOT_PUBLIC_V6 = %w(2001:db8::/32 2001:2::/48 3fff::/20)

    # *kind* is the short class Phase 1.3 stores in `feeds.last_error`: blocked, dns, connect, tls,
    # timeout, too-large, redirects, bad-url, protocol.
    class Error < Exception
      getter kind : String

      def initialize(@kind : String, message : String? = nil)
        super(message || kind)
      end
    end

    record Redirect, status : Int32, url : URI

    # The WHATWG Encoding Standard's labels for windows-1252, as browsers read them: iconv's own
    # ISO-8859-1 and US-ASCII would turn € „ “ – (0x80–0x9F) into control characters or drop them.
    WINDOWS_1252 = Set{"ansi_x3.4-1968", "ascii", "cp1252", "cp819", "csisolatin1", "ibm819", "iso-8859-1",
                       "iso-ir-100", "iso8859-1", "iso88591", "iso_8859-1", "iso_8859-1:1987", "l1", "latin1",
                       "us-ascii", "windows-1252", "x-cp1252"}

    record Result, status : Int32, headers : HTTP::Headers, body : Bytes, url : URI, redirects : Array(Redirect) do
      # The body as a String (ADR-0008): UTF-8 is never transcoded (a byte order mark stays; the
      # feed parser drops it), other charsets are converted, an unknown one falls back to UTF-8
      # with invalid bytes replaced.
      def text : String
        charset = self.charset
        return utf8 if charset.nil? || charset.matches?(/\Autf-?8\z/i)

        charset = "WINDOWS-1252" if WINDOWS_1252.includes?(charset.downcase)
        String.new(body, charset, invalid: :skip)
      rescue ArgumentError
        utf8
      end

      private def utf8 : String
        string = String.new(body)
        string.valid_encoding? ? string : string.scrub
      end

      # From Content-Type, else an XML declaration or a <meta charset> in the first kilobyte.
      private def charset : String?
        headers["Content-Type"]?.try(&.[/charset\s*=\s*"?([\w.:-]+)/i, 1]?) ||
          String.new(body[0, Math.min(body.size, 1024)]).scrub
            .match(/<\?xml[^>]*encoding\s*=\s*["']([\w.:-]+)|<meta[^>]+charset\s*=\s*["']?([\w.:-]+)/i)
            .try { |m| m[1]? || m[2]? }
      end
    end

    # Host name to IP addresses. Specs replace it, so they need no DNS (ADR-0020).
    class_property resolver : Proc(String, Array(String)) = ->(host : String) do
      Socket::Addrinfo.tcp(host, 80).map(&.ip_address.address).uniq
    end

    # Opens the TCP connection to an address that already passed `allowed?`. Specs replace it to see
    # which address was dialed without reaching a private network.
    DIALER = ->(address : Socket::IPAddress, timeout : Time::Span) do
      socket = TCPSocket.new(address.family)
      begin
        socket.connect(address, timeout: timeout)
      rescue error
        socket.close
        raise error
      end
      socket
    end
    class_property dialer : Proc(Socket::IPAddress, Time::Span, TCPSocket) = DIALER

    @@allowed_loopback_port : Int32? = nil

    # *before_hop* sees each URL before it is requested, the first one and every redirect; it may
    # raise to stop there (robots.txt for article pages, Phase 2.2).
    def self.get(url : String, deadline : Time::Instant, headers : HTTP::Headers = HTTP::Headers.new,
                 max_bytes : Int32 = FEED_BYTES, max_redirects : Int32 = MAX_REDIRECTS,
                 https_only : Bool = false, allow_private : Bool = true, before_hop : Proc(URI, Nil)? = nil) : Result
      uri = checked_uri(url, https_only)
      redirects = [] of Redirect
      loop do
        before_hop.try &.call(uri)
        result = fetch(uri, deadline, headers, max_bytes, allow_private)
        location = result.headers["Location"]?
        return result.copy_with(redirects: redirects) unless REDIRECTS.includes?(result.status) && location

        raise Error.new("redirects") if redirects.size >= max_redirects
        redirects << Redirect.new(result.status, uri)
        uri = checked_uri(location, https_only, base: uri)
      end
    end

    def self.user_agent : String
      contact = Hedgerow.settings.contact_url
      "Hedgerow/#{Hedgerow::VERSION} (feed reader#{"; +#{contact}" if contact})"
    end

    def self.public_address?(ip : String) : Bool
      bytes = Hedgerow::IPNetwork.parse(ip) || return false
      public?(bytes)
    end

    # Whether a request to *host* may connect to *ip* on *port*.
    def self.allowed?(host : String, ip : String, port : Int32, allow_private : Bool) : Bool
      bytes = Hedgerow::IPNetwork.parse(ip) || return false
      return true if bytes == Bytes[127, 0, 0, 1] && port == @@allowed_loopback_port

      forms = [bytes, embedded_v4(bytes)].compact
      return false if forms.any? { |form| ALWAYS_BLOCKED.any? { |net| Hedgerow::IPNetwork.contains?(net, form) } }
      return true if public?(bytes)
      return false unless allow_private

      name = host.downcase.rchop('.')
      Hedgerow.settings.allowed_private_networks.any? do |entry|
        entry.downcase.rchop('.') == name || forms.any? { |form| Hedgerow::IPNetwork.contains?(entry, form) }
      end
    end

    # The test exception of ADR-0020: exactly 127.0.0.1:<port>, never outside the test environment.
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

    # *url* (a redirect's Location is resolved against *base*) as a URI that may be requested, or a
    # `bad-url` error. Control characters would end up in the request line; a browser strips some of
    # them, we refuse them all.
    private def self.checked_uri(url : String, https_only : Bool, base : URI? = nil) : URI
      raise Error.new("bad-url", "control character") if url.matches?(/[\x00-\x1F\x7F]/)

      uri = begin
        base ? base.resolve(url) : URI.parse(url)
      rescue
        raise Error.new("bad-url") # URI::Error, or OverflowError for a huge port
      end
      scheme = uri.scheme.try(&.downcase)
      host = uri.host
      port = uri.port
      unless (scheme == "https" || (scheme == "http" && !https_only)) && host && !host.empty? && !host.includes?(' ') &&
             uri.userinfo.nil? && (port.nil? || (1..65535).includes?(port))
        raise Error.new("bad-url")
      end
      uri
    end

    # The request line takes visible ASCII only: spaces and other bytes are percent-encoded, as a
    # browser does.
    private def self.request_target(uri : URI) : String
      uri.request_target.gsub(/[^\x21-\x7E]/) { |char| char.to_slice.join { |byte| "%%%02X" % byte } }
    end

    # One request without following redirects. A redirect's body is not read.
    private def self.fetch(uri : URI, deadline : Time::Instant, headers : HTTP::Headers, max_bytes : Int32, allow_private : Bool) : Result
      host = uri.host.not_nil!
      name = host.lchop('[').rchop(']')
      tls = uri.scheme.try(&.downcase) == "https"
      port = uri.port || (tls ? 443 : 80)

      ips = addresses(host, deadline)
      raise Error.new("dns") if ips.empty?
      ips.each { |ip| raise Error.new("blocked", "#{host} resolves to #{ip}") unless allowed?(name, ip, port, allow_private) }

      socket = connect(ips, port, deadline)
      done = Channel(Nil).new(1)
      watchdog(socket, done, deadline)
      begin
        io = tls ? OpenSSL::SSL::Socket::Client.new(socket, sync_close: true, hostname: name.rchop('.')) : socket
        # The caller may set Accept or conditional headers; the transport's own come last, so the
        # checked host is the one asked for, and the byte limit applies to the decoded body.
        request_headers = HTTP::Headers{"Accept" => "*/*"}.merge!(headers)
        request_headers["Host"] = uri.port && uri.port != (tls ? 443 : 80) ? "#{host}:#{port}" : host
        request_headers["User-Agent"] = user_agent
        request_headers["Accept-Encoding"] = "gzip, deflate"
        request_headers["Connection"] = "close"
        # HTTP::Client's own request loop retries on a "reused" connection, and a client built on an
        # IO counts as one. Writing the request and parsing the response directly leaves no path
        # that could open a second connection.
        HTTP::Request.new("GET", request_target(uri), request_headers).to_io(io)
        io.flush
        result = HTTP::Client::Response.from_io?(io, decompress: true) do |response|
          next unless response

          status = response.status_code
          body = if REDIRECTS.includes?(status) && response.headers["Location"]?
                   Bytes.empty
                 else
                   read_limited(response.body_io?, max_bytes)
                 end
          Result.new(status, response.headers, body, uri, [] of Redirect)
        end
        result || raise Error.new("connect", "No response")
      rescue error : Error
        raise error
      rescue IO::TimeoutError
        raise Error.new("timeout")
      rescue error : IO::Error
        raise Error.new(Time.instant >= deadline ? "timeout" : "connect", error.message)
      rescue error : OpenSSL::Error
        raise Error.new(Time.instant >= deadline ? "timeout" : "tls", error.message)
      rescue error
        raise Error.new(Time.instant >= deadline ? "timeout" : "protocol", error.message)
      ensure
        done.send(nil)
        socket.close rescue nil
      end
    end

    # Closes the socket at the deadline, so a server that drips bytes cannot outlast it.
    private def self.watchdog(socket : TCPSocket, done : Channel(Nil), deadline : Time::Instant) : Nil
      spawn do
        select
        when done.receive
        when timeout(deadline - Time.instant)
          socket.close rescue nil
        end
      end
    end

    private def self.read_limited(body : IO?, max_bytes : Int32) : Bytes
      return Bytes.empty unless body

      buffer = IO::Memory.new
      raise Error.new("too-large") if IO.copy(body, buffer, max_bytes + 1) > max_bytes
      buffer.to_slice
    end

    private def self.connect(ips : Array(String), port : Int32, deadline : Time::Instant) : TCPSocket
      error = Error.new("connect")
      ips.each do |ip|
        address = Socket::IPAddress.new(ip, port)
        begin
          socket = dialer.call(address, {CONNECT_TIMEOUT, remaining(deadline)}.min)
          socket.read_timeout = {READ_TIMEOUT, remaining(deadline)}.min
          socket.write_timeout = {READ_TIMEOUT, remaining(deadline)}.min
          return socket
        rescue IO::TimeoutError
          error = Error.new("timeout")
        rescue failure : Socket::Error
          error = Error.new("connect", failure.message)
        end
      end
      raise error
    end

    # IP literals are parsed here and never reach the resolver. Names are resolved in a fiber, so
    # the deadline covers the lookup too.
    private def self.addresses(host : String, deadline : Time::Instant) : Array(String)
      if host.starts_with?('[')
        ip = host[1...-1]
        raise Error.new("bad-url") if ip.includes?('%') || Hedgerow::IPNetwork.parse(ip).nil?
        return [ip]
      end

      name = host.downcase
      if ip = ipv4_literal(name)
        return [ip]
      end

      lookup = Channel(Array(String)).new(1)
      spawn do
        lookup.send(begin
          resolver.call(name.rchop('.'))
        rescue
          [] of String
        end)
      end
      select
      when ips = lookup.receive
        ips
      when timeout(remaining(deadline))
        raise Error.new("timeout")
      end
    end

    # The WHATWG URL host parser's IPv4 rules, as browsers apply them: `2130706433`, `0x7f000001`,
    # `0177.0.0.1` and `127.1` are all 127.0.0.1. A host whose last label is a number must parse,
    # otherwise it is not a valid URL. Returns nil for an ordinary name.
    private def self.ipv4_literal(host : String) : String?
      parts = host.split('.')
      parts.pop if parts.size > 1 && parts.last.empty?
      return unless parts.last.matches?(/\A(\d+|0x[0-9a-f]*)\z/)
      raise Error.new("bad-url") if parts.size > 4

      numbers = parts.map { |part| ipv4_number(part) || raise Error.new("bad-url") }
      last = numbers.pop
      raise Error.new("bad-url") if numbers.any?(&.> 255) || last >= 256_u64 ** (4 - numbers.size)

      value = last
      numbers.each_with_index { |number, index| value += number << (8 * (3 - index)) }
      {24, 16, 8, 0}.map { |shift| (value >> shift) & 0xFF }.join('.')
    end

    private def self.ipv4_number(part : String) : UInt64?
      digits, base = if part.starts_with?("0x")
                       {part[2..], 16}
                     elsif part.size > 1 && part.starts_with?('0')
                       {part[1..], 8}
                     else
                       {part, 10}
                     end
      return 0_u64 if digits.empty? && !part.empty?
      return unless digits.matches?(base == 16 ? /\A[0-9a-f]+\z/ : base == 8 ? /\A[0-7]+\z/ : /\A[0-9]+\z/)

      digits.to_u64?(base)
    end

    private def self.public?(bytes : Bytes) : Bool
      if v4 = embedded_v4(bytes)
        public?(v4)
      elsif bytes.size == 4
        NOT_PUBLIC_V4.none? { |net| Hedgerow::IPNetwork.contains?(net, bytes) }
      else
        Hedgerow::IPNetwork.contains?("2000::/3", bytes) && NOT_PUBLIC_V6.none? { |net| Hedgerow::IPNetwork.contains?(net, bytes) }
      end
    end

    # The IPv4 inside an IPv4-mapped (::ffff:0:0/96), NAT64 (64:ff9b::/96) or 6to4 (2002::/16)
    # address.
    private def self.embedded_v4(bytes : Bytes) : Bytes?
      return unless bytes.size == 16

      if Hedgerow::IPNetwork.contains?("::ffff:0:0/96", bytes) || Hedgerow::IPNetwork.contains?("64:ff9b::/96", bytes)
        bytes[12, 4]
      elsif Hedgerow::IPNetwork.contains?("2002::/16", bytes)
        bytes[2, 4]
      end
    end

    private def self.remaining(deadline : Time::Instant) : Time::Span
      left = deadline - Time.instant
      raise Error.new("timeout") unless left.positive?
      left
    end
  end
end
