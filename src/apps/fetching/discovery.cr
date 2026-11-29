require "lexbor"
require "uri"
require "./feed_parser"
require "./safe_http"
require "./sanitizer"

module Fetching
  # Finds the feeds behind a URL (ADR-0008), in this order: the URL itself, `<link rel="alternate">`
  # with a feed type, `<a href>` that looks like a feed, the well-known paths. It stops at the first
  # step that confirms a feed. Every request shares one deadline.
  module Discovery
    DEADLINE       = 10.seconds
    MAX_CANDIDATES = 5
    FEED_TYPES     = %w(application/rss+xml application/atom+xml application/rdf+xml application/feed+json application/json).to_set
    FEED_PATH      = %r{/(?:feed|rss|atom)|\.(?:xml|rss|atom)\z}i
    WELL_KNOWN     = %w(/feed /feed.xml /rss /rss.xml /atom.xml /index.xml /feed.json)
    HTTP           = {"http", "https"}

    # *url* is the URL to store: where the feed answered, unless the redirect chain began with a
    # temporary redirect, then the URL requested (ADR-0008). *headers* carry the validators.
    record Found, url : String, feed : FeedParser::Feed, headers : ::HTTP::Headers

    # The message is for the user; *key* names it in the locale files. *kind* is the
    # `SafeHTTP::Error` kind of the request for the URL itself when that request failed, so a caller
    # can tell an unreachable or blocked address from a page without a feed.
    class Error < Exception
      getter key : String
      getter kind : String?

      def initialize(@key : String, @kind : String? = nil)
        super(I18n.t(key))
      end
    end

    def self.find(url : String, deadline : Time::Instant = Time.instant + DEADLINE) : Array(Found)
      failure = nil
      found = search(url, deadline) { |kind| failure = kind }
      raise Error.new("fetching.discovery.not_found", failure) if found.empty?
      found
    end

    private def self.search(url : String, deadline : Time::Instant, &failed : String? ->) : Array(Found)
      page = begin
        SafeHTTP.get(url, deadline).tap { failed.call(nil) }
      rescue error : SafeHTTP::Error
        timed_out! if error.kind == "timeout"
        failed.call(error.kind)
        if error.kind == "dns"
          # A bare host without a DNS record is retried once with www. (ADR-0008).
          www = with_www(url)
          return www ? search(www, deadline, &failed) : [] of Found
        end
        nil # blocked, refused and the like: no page to read, the well-known paths may still answer
      end

      origin = page.try(&.url) || URI.parse(url)
      seen = {url, origin.to_s}
      steps = [] of Array(String)
      if page && page.status.in?(200..299)
        confirm(page).try { |found| return [found] }
        # The bounded parse (src/ext/lexbor_bounded_parse.cr): lexbor alone is quadratic in nesting,
        # options and attributes, and this runs inside a web request. A page it refuses still has the
        # well-known paths.
        html = begin
          Lexbor::Parser.bounded(page.text)
        rescue Lexbor::LibError
          nil
        end
        if html
          # What a page links to has no bound, so these steps try at most 5 candidates each. The
          # well-known paths are a fixed list and are all tried, in order (owner's reading of ADR-0008).
          steps << links(html, page.url).uniq.reject(&.in?(seen)).first(MAX_CANDIDATES)
          steps << anchors(html, page.url).uniq.reject(&.in?(seen)).first(MAX_CANDIDATES)
          html.free
        end
      end
      steps << WELL_KNOWN.map { |path| URI.new(scheme: origin.scheme, host: origin.host, port: origin.port, path: path).to_s }
        .reject(&.in?(seen))

      steps.each do |candidates|
        found = candidates.compact_map { |candidate| try(candidate, deadline) }
        return found.uniq(&.url) unless found.empty?
      end
      [] of Found
    end

    private def self.try(url : String, deadline : Time::Instant) : Found?
      confirm(SafeHTTP.get(url, deadline))
    rescue error : SafeHTTP::Error
      timed_out! if error.kind == "timeout"
      nil
    end

    private def self.confirm(result : SafeHTTP::Result) : Found?
      return unless result.status == 200 # ADR-0008: a feed is a 200 with a parsable document
      first = result.redirects.first?
      url = first && !first.status.in?(301, 308) ? first.url : result.url
      Found.new(url.to_s, FeedParser.parse(result.text, result.url), result.headers)
    rescue FeedParser::NotAFeed
      nil
    end

    private def self.links(html : Lexbor::Parser, base : URI) : Array(String)
      html.css("link[href]").to_a.compact_map do |link|
        next unless link.attribute_by("rel").try(&.downcase.split.includes?("alternate"))
        next unless FEED_TYPES.includes?(link.attribute_by("type").try(&.split(';').first.strip.downcase))
        Sanitizer.url(link.attribute_by("href").not_nil!, base, HTTP)
      end
    end

    private def self.anchors(html : Lexbor::Parser, base : URI) : Array(String)
      html.css("a[href]").to_a.compact_map do |anchor|
        url = Sanitizer.url(anchor.attribute_by("href").not_nil!, base, HTTP)
        url if url && URI.parse(url).path.matches?(FEED_PATH)
      end
    end

    private def self.with_www(url : String) : String?
      uri = URI.parse(url)
      host = uri.host.presence || return
      return if host.starts_with?("www.") || host.starts_with?('[') || host.matches?(/\A[\d.]+\z/)
      uri.host = "www.#{host}"
      uri.to_s
    end

    private def self.timed_out! : NoReturn
      raise Error.new("fetching.discovery.timeout")
    end
  end
end
