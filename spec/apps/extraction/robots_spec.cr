require "../../spec_helper"
require "http/server"

private alias Robots = Extraction::Robots

private def allows?(robots_txt : String, target : String) : Bool
  Robots.allows?(Robots.rules(robots_txt), target)
end

private def deadline : Time::Instant
  Time.instant + 5.seconds
end

# How long the cache keeps *key*, read the way Marten's store writes a small entry: one prefix
# byte (0 = not compressed), then the packed entry.
private def cached_for(key : String) : Time::Span
  raw = Marten.cache.read(key, raw: true) || fail "#{key} is not cached"
  raw[0].should eq '\0'
  expires_at = Marten::Cache::Entry.unpack(raw.byte_slice(1)).expires_at || fail "#{key} never expires"
  (expires_at - Time.utc.to_unix_f).seconds
end

# A server whose robots.txt always answers *status* with *body*; returns it and a request counter.
private def status_server(status : Int32, body : String = "") : {HTTP::Server, Int32, Array(Int32)}
  requests = [0]
  server = HTTP::Server.new do |context|
    requests[0] += 1
    context.response.status_code = status
    context.response.print body
  end
  port = server.bind_tcp("127.0.0.1", 0).port
  spawn { server.listen }
  Fiber.yield
  {server, port, requests}
end

describe Extraction::Robots do
  describe "rules" do
    it "disallows what Disallow names, as a prefix" do
      txt = "User-agent: *\nDisallow: /private\n"
      allows?(txt, "/private").should be_false
      allows?(txt, "/private/notes.html").should be_false
      allows?(txt, "/privately").should be_false
      allows?(txt, "/public/story.html").should be_true
    end

    it "lets the longest match decide, and Allow win a tie" do
      txt = "User-agent: *\nDisallow: /docs\nAllow: /docs/public\nDisallow: /docs/public/drafts\n"
      allows?(txt, "/docs/secret.html").should be_false
      allows?(txt, "/docs/public/guide.html").should be_true
      allows?(txt, "/docs/public/drafts/next.html").should be_false
      allows?("User-agent: *\nDisallow: /page\nAllow: /page\n", "/page").should be_true
      allows?("User-agent: *\nAllow: /page\nDisallow: /page\n", "/page").should be_true
    end

    it "reads * as any characters and a final $ as the end of the path" do
      txt = "User-agent: *\nDisallow: /*.pdf\nDisallow: /*.atom$\nDisallow: /fish*\nDisallow: /$\n"
      allows?(txt, "/files/report.pdf").should be_false
      allows?(txt, "/files/report.pdf?download=1").should be_false
      allows?(txt, "/releases.atom").should be_false
      allows?(txt, "/releases.atom?page=2").should be_true
      allows?(txt, "/fish").should be_false
      allows?(txt, "/fishing/boats.html").should be_false
      allows?(txt, "/").should be_false
      allows?(txt, "/index.html").should be_true
    end

    it "matches the query string too" do
      txt = "User-agent: *\nDisallow: /*?print=1\n"
      allows?(txt, "/story.html?print=1").should be_false
      allows?(txt, "/story.html").should be_true
    end

    it "follows the Hedgerow group over the * group, matching the product token case-insensitively" do
      txt = "User-agent: *\nDisallow: /\n\nUser-agent: Hedgerow\nDisallow: /private\n"
      allows?(txt, "/news/story.html").should be_true
      allows?(txt, "/private/notes.html").should be_false
      allows?("User-agent: HEDGEROW/2.0\nDisallow: /a\n\nUser-agent: *\nDisallow: /\n", "/b").should be_true
      allows?("User-agent: Hedgerow-Images\nDisallow: /\n", "/b").should be_true
      allows?("User-agent: Otherbot\nDisallow: /\n", "/b").should be_true
    end

    it "reads several user-agent lines as one group and merges the groups of one agent" do
      txt = "User-agent: Otherbot\nUser-agent: Hedgerow\nDisallow: /a\n\nUser-agent: hedgerow\nDisallow: /b\n\n" \
            "User-agent: *\nDisallow: /c\n"
      allows?(txt, "/a").should be_false
      allows?(txt, "/b").should be_false
      allows?(txt, "/c").should be_true
    end

    it "ignores rules outside a group, comments, an empty Disallow and other records; reads a BOM and CRLF" do
      txt = "﻿Disallow: /orphan\r\n# a comment\r\nUser-agent: * # everyone\r\nDisallow: /tmp # scratch\r\n" \
            "Disallow:\r\nCrawl-delay: 10\r\nSitemap: https://example.test/sitemap.xml\r\n"
      allows?(txt, "/orphan").should be_true
      allows?(txt, "/tmp/file").should be_false
      allows?(txt, "/anything").should be_true
      allows?("﻿User-agent: *\nDisallow: /\n", "/x").should be_false
    end

    it "compares non-ASCII paths percent-encoded" do
      txt = "User-agent: *\nDisallow: /über\n"
      allows?(txt, "/%C3%BCber/x").should be_false
      allows?(txt, "/über/x").should be_false
      allows?(txt, "/uber/x").should be_true
    end

    it "decodes unreserved characters and ignores the case of hex digits (RFC 9309 2.2.2)" do
      allows?("User-agent: *\nDisallow: /~anna\n", "/%7Eanna/notes.html").should be_false
      allows?("User-agent: *\nDisallow: /%7eanna\n", "/~anna/notes.html").should be_false
      allows?("User-agent: *\nDisallow: /%c3%bc\n", "/ü/x").should be_false
      allows?("User-agent: *\nDisallow: /a%2Fb\n", "/a/b").should be_true # a reserved / stays encoded
    end

    it "reads a lone CR as the end of a line" do
      allows?("User-agent: *\rDisallow: /private\rAllow: /\r", "/private/x").should be_false
    end

    it "matches a pattern full of stars without backtracking" do
      txt = "User-agent: *\nDisallow: /#{"a*" * 5_000}b$\n"
      started = Time.instant
      allows?(txt, "/" + "a" * 100_000).should be_true
      (Time.instant - started).should be < 2.seconds
    end

    it "reads 2,000 rules for Hedgerow, and disallows everything beyond that" do
      txt = "User-agent: *\n" + (1..2_000).join { |n| "Disallow: /closed-#{n}\n" }
      Robots.rules(txt).size.should eq 2_000
      allows?(txt, "/open").should be_true
      allows?(txt + "Disallow: /closed-2001\n", "/open").should be_false
      Robots.rules(txt + "Disallow: /closed-2001\n").should eq Robots::DISALLOW_ALL
      # Only the groups that apply count: other crawlers' rules cost no time here.
      other = "User-agent: OtherBot\n" + (1..5_000).join { |n| "Disallow: /x-#{n}\n" }
      allows?(other + "User-agent: *\nDisallow: /closed\n", "/open").should be_true
    end

    it "disallows everything when the patterns for Hedgerow take more than 64 KB" do
      allows?("User-agent: *\nDisallow: /#{"a" * (64 * 1024 - 1)}\n", "/open").should be_true
      Robots.rules("User-agent: *\nDisallow: /#{"a" * (64 * 1024)}\n").should eq Robots::DISALLOW_ALL
      allows?("User-agent: OtherBot\nDisallow: /#{"a" * 100_000}\nUser-agent: *\nDisallow: /closed\n", "/open").should be_true
    end

    it "matches many star patterns against a long path in linear time" do
      txt = "User-agent: *\n" + "Disallow: /#{"*a" * 4_000}\n" * 300
      started = Time.instant
      allows?(txt, "/" + "a" * 8_000).should be_false
      (Time.instant - started).should be < 2.seconds
    end
  end

  describe ".allowed?" do
    it "fetches robots.txt through SafeHTTP once and caches it for 24 hours" do
      server = HedgerowTest::FixtureServer.new(fixtures_root: File.expand_path("spec/fixtures/robots")).start
      Fetching::SafeHTTP.allow_loopback_for_specs!(server.port)
      Robots.allowed?(server.url("/news/story.html"), deadline).should be_true
      Robots.allowed?(server.url("/private/notes.html"), deadline).should be_false
      server.request_count("/robots.txt").should eq 1
      server.headers_for("/robots.txt").not_nil!["User-Agent"].should start_with "Hedgerow/"
      (cached_for("robots:http://127.0.0.1:#{server.port}") - 24.hours).abs.should be < 1.minute
    ensure
      server.try &.close
    end

    it "allows everything when robots.txt is missing, and caches that answer" do
      server = HedgerowTest::FixtureServer.new(fixtures_root: File.expand_path("spec/fixtures/feeds")).start # no robots.txt: 404
      Fetching::SafeHTTP.allow_loopback_for_specs!(server.port)
      Robots.allowed?(server.url("/page.html"), deadline).should be_true
      Robots.allowed?(server.url("/private/page.html"), deadline).should be_true
      server.request_count("/robots.txt").should eq 1
    ensure
      server.try &.close
    end

    it "keeps one cache entry per scheme, host and port" do
      first = HedgerowTest::FixtureServer.new(fixtures_root: File.expand_path("spec/fixtures/robots")).start
      second = HedgerowTest::FixtureServer.new.start
      Fetching::SafeHTTP.allow_loopback_for_specs!(first.port)
      Robots.allowed?(first.url("/private/notes.html"), deadline).should be_false
      Fetching::SafeHTTP.allow_loopback_for_specs!(second.port)
      Robots.allowed?(second.url("/private/notes.html"), deadline).should be_true
      Robots.allowed?(first.url("/private/notes.html"), deadline).should be_false # cached
      Robots.allowed?(first.url("/private/notes.html").sub("127.0.0.1", "127.0.0.1".upcase), deadline).should be_false
      Marten.cache.read("robots:https://127.0.0.1:#{first.port}").should be_nil # the scheme is part of the key
      first.request_count("/robots.txt").should eq 1
      second.request_count("/robots.txt").should eq 1
    ensure
      first.try &.close
      second.try &.close
    end

    it "raises on a server error or 429, caches nothing, and asks again next time" do
      {503, 500, 429}.each do |status|
        Marten.cache.clear
        server, port, requests = status_server(status)
        begin
          Fetching::SafeHTTP.allow_loopback_for_specs!(port)
          url = "http://127.0.0.1:#{port}/news/story.html"
          2.times do
            error = expect_raises(Fetching::SafeHTTP::Error) { Robots.allowed?(url, deadline) }
            error.kind.should eq "http-#{status}"
          end
          requests[0].should eq 2
        ensure
          server.close
        end
      end
    end

    it "raises when robots.txt cannot be fetched, and is false for a URL it does not check" do
      server, port, _ = status_server(200)
      server.close
      Fetching::SafeHTTP.allow_loopback_for_specs!(port)
      refused = expect_raises(Fetching::SafeHTTP::Error) { Robots.allowed?("http://127.0.0.1:#{port}/news/story.html", deadline) }
      refused.kind.should eq "connect"
      blocked = expect_raises(Fetching::SafeHTTP::Error) { Robots.allowed?("http://10.0.0.5/news/story.html", deadline) }
      blocked.kind.should eq "blocked" # ADR-0009
      Robots.allowed?("ftp://example.test/file", deadline).should be_false
      Robots.allowed?("http://example.test:99999999999/story.html", deadline).should be_false
    end

    it "disallows everything for a robots.txt with more than 2,000 rules, and caches that answer" do
      server, port, requests = status_server(200, "User-agent: *\n" + (1..2_001).join { |n| "Disallow: /closed-#{n}\n" })
      Fetching::SafeHTTP.allow_loopback_for_specs!(port)
      2.times { Robots.allowed?("http://127.0.0.1:#{port}/open", deadline).should be_false }
      requests[0].should eq 1
    ensure
      server.try &.close
    end

    it "keeps at most #{Robots::MAX_ORIGINS} origins cached, dropping the oldest" do
      SpecFeeds.with_fixtures do |server|
        Fetching::SafeHTTP.resolver = ->(host : String) { host.ends_with?(".test") ? ["127.0.0.1"] : [] of String }
        (0..Robots::MAX_ORIGINS).each { |n| Robots.allowed?("http://h#{n}.test:#{server.port}/page", deadline).should be_true }
        Marten.cache.read("robots:http://h0.test:#{server.port}").should be_nil
        Marten.cache.read("robots:http://h1.test:#{server.port}").should_not be_nil
        Marten.cache.read("robots:http://h#{Robots::MAX_ORIGINS}.test:#{server.port}").should_not be_nil
      end
    end

    it "disallows everything for a robots.txt over 512 KB, and caches that answer" do
      server, port, requests = status_server(200, "User-agent: *\nAllow: /\n" + "#" * 600_000)
      Fetching::SafeHTTP.allow_loopback_for_specs!(port)
      2.times { Robots.allowed?("http://127.0.0.1:#{port}/news/story.html", deadline).should be_false }
      requests[0].should eq 1
    ensure
      server.try &.close
    end
  end
end
