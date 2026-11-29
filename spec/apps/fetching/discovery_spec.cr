require "../../spec_helper"
require "../../support/fixture_server"
require "http/server"

private alias Discovery = Fetching::Discovery

private def with_fixtures(root = File.expand_path("spec/fixtures"), &)
  server = HedgerowTest::FixtureServer.new(fixtures_root: root).start
  Fetching::SafeHTTP.allow_loopback_for_specs!(server.port)
  yield server
ensure
  server.try &.close
end

private def expect_error(key : String, &) : Discovery::Error
  error = expect_raises(Discovery::Error) { yield }
  error.key.should eq "fetching.discovery.#{key}"
  error
end

describe Fetching::Discovery do
  it "has one 10 s deadline" do
    Discovery::DEADLINE.should eq 10.seconds
  end

  it "takes the URL itself when it is a feed" do
    with_fixtures do |server|
      found = Discovery.find(server.url("/feeds/atom.xml"))
      found.map(&.url).should eq [server.url("/feeds/atom.xml")]
      found.first.feed.title.should eq "Hedgerow Test Feed"
      server.request_count("/feeds/atom.xml").should eq 1
    end
  end

  it "takes <link rel=alternate> with a feed type and stops there" do
    with_fixtures do |server|
      found = Discovery.find(server.url("/discovery/link.html"))
      found.map(&.url).should eq [server.url("/feeds/rss2.xml"), server.url("/feeds/atom.xml")]
      server.request_count("/feeds/jsonfeed10.json").should eq 0 # rel=stylesheet
      server.request_count("/feeds/jsonfeed11.json").should eq 0 # type text/html
      server.request_count("/feeds/rss1.rdf").should eq 0        # step 3 does not run
      server.request_count("/feed").should eq 0                  # nor step 4
    end
  end

  it "takes <a href> that looks like a feed when there are no feed links" do
    with_fixtures do |server|
      Discovery.find(server.url("/discovery/anchors.html")).map(&.url).should eq [server.url("/feeds/rss1.rdf")]
      server.request_count("/about").should eq 0
      server.request_count("/feed").should eq 0
    end
  end

  it "tries the well-known paths on the page's origin last" do
    with_fixtures(File.expand_path("spec/fixtures/discovery/site")) do |server|
      Discovery.find(server.url("/index.html")).map(&.url).should eq [server.url("/rss.xml")]
      %w(/feed /feed.xml /rss /rss.xml).each { |path| server.request_count(path).should eq(1), path }
    end
  end

  it "tries every well-known path in order, the last one included" do
    with_fixtures(File.expand_path("spec/fixtures/discovery/json-only")) do |server|
      Discovery.find(server.url("/index.html")).map(&.url).should eq [server.url("/feed.json")]
      server.requests.should eq ["/index.html"] + Discovery::WELL_KNOWN
    end
  end

  it "tries at most 5 feed-looking anchors" do
    with_fixtures do |server|
      expect_error("not_found") { Discovery.find(server.url("/discovery/many-anchors.html")) }
      (1..5).each { |n| server.request_count("/missing/a#{n}.xml").should eq 1 }
      server.request_count("/missing/a6.xml").should eq 0
      server.request_count("/missing/a7.xml").should eq 0
    end
  end

  it "tries at most 5 candidates per step and says when it finds nothing" do
    with_fixtures do |server|
      error = expect_error("not_found") { Discovery.find(server.url("/discovery/many-links.html")) }
      error.message.should eq "No feed found at this address."
      (1..5).each { |n| server.request_count("/missing/#{n}.xml").should eq 1 }
      server.request_count("/missing/6.xml").should eq 0
      server.request_count("/missing/7.xml").should eq 0
    end
  end

  it "retries a host without a DNS record with www." do
    with_fixtures do |server|
      lookups = [] of String
      Fetching::SafeHTTP.resolver = ->(host : String) do
        lookups << host
        host == "www.blog.test" ? ["127.0.0.1"] : [] of String
      end
      found = Discovery.find("http://blog.test:#{server.port}/feeds/rss2.xml")
      found.map(&.url).should eq ["http://www.blog.test:#{server.port}/feeds/rss2.xml"]
      lookups.first(2).should eq ["blog.test", "www.blog.test"]

      expect_error("not_found") { Discovery.find("http://www.nothing.test/") }
      lookups.should_not contain("www.www.nothing.test")
    end
  end

  it "parses the page within lexbor's bounds: a hostile page answers at once, and the well-known paths still count" do
    feed = File.read("spec/fixtures/feeds/rss2.xml")
    # 100,000 nested <div> (1.1 MB) take lexbor alone about 9 s (src/ext/lexbor_bounded_parse.cr).
    hostile = %(<html><head></head><body>#{"<div>" * 100_000}<link rel="alternate" type="application/rss+xml" href="/linked.xml"></body></html>)
    server = HTTP::Server.new do |context|
      case context.request.path
      when "/"                       then context.response.content_type = "text/html"; context.response.print hostile
      when "/feed", "/linked.xml"   then context.response.content_type = "application/rss+xml"; context.response.print feed
      else                                context.response.status_code = 404
      end
    end
    port = server.bind_tcp("127.0.0.1", 0).port
    spawn { server.listen }
    Fiber.yield
    Fetching::SafeHTTP.allow_loopback_for_specs!(port)
    started = Time.instant
    found = Discovery.find("http://127.0.0.1:#{port}/")
    (Time.instant - started).should be < 1.second
    found.map(&.url).should eq ["http://127.0.0.1:#{port}/feed"] # the link was never read
  ensure
    server.try &.close
  end

  it "stops at the default 10 s deadline with \"No feed found in time\"" do
    with_fixtures do |server|
      started = Time.instant
      expect_error("timeout") { Discovery.find(server.url("/slow?ms=11000")) }
      (Time.instant - started).should be_close(10.seconds, 0.5.seconds)
    end
  end

  it "stops the whole search at its deadline with \"No feed found in time\"" do
    with_fixtures do |server|
      started = Time.instant
      error = expect_error("timeout") { Discovery.find(server.url("/slow?ms=3000"), Time.instant + 1.second) }
      error.message.should eq "No feed found in time."
      (Time.instant - started).should be < 1.5.seconds

      # Five candidates of 400 ms each share the one deadline: the third runs out of time.
      started = Time.instant
      expect_error("timeout") { Discovery.find(server.url("/discovery/slow-links.html"), Time.instant + 1.second) }
      (Time.instant - started).should be < 1.5.seconds
      server.request_count("/slow").should be <= 4
    end
  end
end
