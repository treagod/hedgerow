require "uri"

module Extraction
  # robots.txt for article pages (ADR-0012; subscribed feeds ignore it, ADR-0008), read as RFC 9309
  # says. Fetched only through SafeHTTP and cached per scheme, host and port for 24 h. When it cannot
  # be read now (a network error, 429 or a server error), `allowed?` raises SafeHTTP::Error and
  # caches nothing: the page may be fetched later, which a Disallow never allows.
  module Robots
    AGENT     = "hedgerow" # the product token of SafeHTTP's User-Agent
    TTL       = 24.hours
    MAX_BYTES = 512 * 1024 # RFC 9309 2.5: at least 500 KiB; a larger file disallows everything

    record Rule, allow : Bool, pattern : String

    DISALLOW_ALL = [Rule.new(false, "/")]

    # False for a Disallow and for a URL that is not http(s); raises Fetching::SafeHTTP::Error when
    # robots.txt cannot be read now.
    def self.allowed?(url : String, deadline : Time::Instant) : Bool
      uri = URI.parse(url)
      scheme = uri.scheme.try(&.downcase)
      host = uri.host.presence
      return false unless host && scheme.in?("http", "https")

      origin = "#{scheme}://#{host.downcase}:#{uri.port || (scheme == "https" ? 443 : 80)}"
      allows?(rules_for(origin, deadline), uri.request_target)
    rescue URI::Error
      false
    end

    # The rules of every group for Hedgerow, or else of every group for all crawlers (`*`).
    def self.rules(robots_txt : String) : Array(Rule)
      groups = [] of {Array(String), Array(Rule)}
      after_agent = false
      robots_txt.lchop('﻿').split(/\r\n?|\n/).each do |line| # RFC 9309 allows a lone CR too
        key, colon, value = line.split('#', 2)[0].partition(':')
        next if colon.empty?
        value = value.strip
        case key.strip.downcase
        when "user-agent"
          groups << {[] of String, [] of Rule} unless after_agent
          groups.last[0] << (value[/\A[A-Za-z_-]+/]? || value).downcase
          after_agent = true
        when "allow", "disallow"
          if (group = groups.last?) && !value.empty?
            group[1] << Rule.new(key.strip.downcase == "allow", encode(value))
          end
          after_agent = false
        end
      end
      own = groups.select(&.[0].includes?(AGENT))
      own = groups.select(&.[0].includes?("*")) if own.empty?
      own.flat_map(&.[1])
    end

    # The longest matching pattern decides, Allow on a tie; a path no rule matches is allowed.
    def self.allows?(rules : Array(Rule), target : String) : Bool
      path = encode(target)
      best = nil
      rules.each do |rule|
        next unless match?(rule.pattern, path)
        size = rule.pattern.bytesize
        if best.nil? || size > best.pattern.bytesize || (size == best.pattern.bytesize && rule.allow)
          best = rule
        end
      end
      best.nil? || best.allow
    end

    private def self.rules_for(origin : String, deadline : Time::Instant) : Array(Rule)
      key = "robots:#{origin}"
      if cached = Marten.cache.read(key)
        return cached.lines.map { |line| Rule.new(line[0] == 'A', line[1..]) }
      end

      rules = begin
        result = Fetching::SafeHTTP.get("#{origin}/robots.txt", deadline, max_bytes: MAX_BYTES)
        case result.status
        when 200..299 then rules(result.text)
        when 429      then unreachable(result.status)
        when 400..499 then [] of Rule # unavailable: no restrictions
        else               unreachable(result.status) # RFC 9309 2.3.1.4 (5xx), and anything else
        end
      rescue error : Fetching::SafeHTTP::Error
        raise error unless error.kind == "too-large"
        DISALLOW_ALL
      end
      Marten.cache.write(key, rules.join('\n') { |rule| "#{rule.allow ? 'A' : 'D'}#{rule.pattern}" }, expires_in: TTL)
      rules
    end

    private def self.unreachable(status : Int32) : NoReturn
      raise Fetching::SafeHTTP::Error.new("http-#{status}", "robots.txt answered #{status}")
    end

    # `*` stands for any characters and a final `$` for the end of the path. The pieces between the
    # stars are found leftmost, in order, so a pattern full of stars cannot backtrack.
    private def self.match?(pattern : String, path : String) : Bool
      anchored = pattern.ends_with?('$')
      pieces = (anchored ? pattern.rchop : pattern).split('*')
      first = pieces.shift
      return false unless path.starts_with?(first)
      return !anchored || first.bytesize == path.bytesize if pieces.empty?

      # Byte offsets: String#index walks the characters up to its offset first.
      position = first.bytesize
      last = pieces.pop
      pieces.each do |piece|
        index = path.byte_index(piece, position) || return false
        position = index + piece.bytesize
      end
      anchored ? path.bytesize - last.bytesize >= position && path.ends_with?(last) : !path.byte_index(last, position).nil?
    end

    # RFC 9309 2.2.2: paths and patterns compare percent-encoded, with an unreserved character
    # decoded and hex digits in upper case. From here on paths are ASCII.
    private def self.encode(value : String) : String
      value.gsub(/%([0-9A-Fa-f]{2})|[^\x21-\x7E]/) do |match, found|
        if hex = found[1]?
          char = hex.to_i(16).chr
          char.ascii_alphanumeric? || char.in?('-', '.', '_', '~') ? char.to_s : "%#{hex.upcase}"
        else
          match.to_slice.join { |byte| "%%%02X" % byte }
        end
      end
    end
  end
end
