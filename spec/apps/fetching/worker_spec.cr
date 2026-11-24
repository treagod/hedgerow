require "../../spec_helper"

private alias Worker = Fetching::Worker

private BASE = 30.minutes

# A due feed with a subscriber, so a tick selects it.
private def due_feed(url : String, **values) : Feeds::Feed
  feed = SpecFeeds.feed(url, **values)
  SpecFeeds.subscribe(SpecAccounts.create_user("#{Random::Secure.hex(4)}@example.test"), feed)
  feed
end

# Fetches *path* once as a feed with *failures* earlier failures and returns the stored outcome.
private def outcome(url : String, failures : Int32 = 0, deadline : Time::Span = 5.seconds, **values) : {Feeds::Feed, Time}
  feed = SpecFeeds.feed(url, **{failure_count: failures}.merge(values))
  started = Time.utc
  Worker.process(feed, feed.locked_until!, Time.instant + deadline)
  {feed.reload, started}
end

private def expect_failure(feed : Feeds::Feed, started : Time, error : String, failures : Int32) : Nil
  feed.last_error.should eq error
  feed.failure_count.should eq failures
  feed.active?.should be_true
  feed.locked_until.should eq Feeds::Feed::EPOCH
  feed.last_fetched_at.not_nil!.should be_close(started, 5.seconds)
  delay = {BASE * 2 ** failures, 24.hours}.min
  (feed.next_fetch_at!.not_nil! - started).should be_close(delay * 1.05, delay * 0.05 + 5.seconds) # + 0–10 % jitter
end

private def wait_until(&) : Nil
  deadline = Time.instant + 5.seconds
  until yield
    raise "timed out" if Time.instant > deadline
    sleep 10.milliseconds
  end
end

describe Fetching::Worker do
  describe "claim (ADR-0007)" do
    it "lets exactly one of two racing claims on a feed both selected succeed" do
      feed = due_feed("https://a.test/feed")
      id = feed.pk!.as(Int64)
      2.times { Feeds::Queries.due_feeds(Time.utc, Worker::BATCH).map(&.[0]).should eq [id] }
      SpecFeeds.concurrently([1, 2]) { Worker.claim(id) }.count(&.nil?).should eq 1
    end

    it "fetches a feed once when two ticks run at the same time" do
      SpecFeeds.with_fixtures do |server|
        feed = due_feed(server.url("/feeds/atom.xml"))
        selected = SpecFeeds.concurrently([1, 2]) { Worker.new.tick }
        selected.flatten.uniq.should eq [feed.pk]
        server.request_count("/feeds/atom.xml").should eq 1
        feed.entries.count.should eq 2
      end
    end

    it "claims an expired lock, not a live one, and never an inactive feed" do
      now = Time.utc
      expired = due_feed("https://a.test/feed", next_fetch_at: now - 1.minute, locked_until: now - 1.second)
      live = due_feed("https://b.test/feed", next_fetch_at: now - 1.minute, locked_until: now + 1.minute)
      inactive = due_feed("https://c.test/feed", next_fetch_at: now - 1.minute, active: false)
      Worker.claim(expired.pk!.as(Int64), now).should eq Worker.lease(now)
      expired.reload.locked_until.not_nil!.should be_close(now + Worker::LOCK, 1.millisecond)
      Worker.claim(live.pk!.as(Int64), now).should be_nil
      Worker.claim(inactive.pk!.as(Int64), now).should be_nil
    end

    it "gives a worker that claims a feed after another one fetched it 0 rows" do
      SpecFeeds.with_fixtures do |server|
        feed = due_feed(server.url("/feeds/atom.xml"))
        selected = Feeds::Queries.due_feeds(Time.utc, Worker::BATCH).map(&.[0])
        selected.should eq [feed.pk]
        Worker.new.tick
        Worker.claim(feed.pk!.as(Int64)).should be_nil # no longer due
        server.request_count("/feeds/atom.xml").should eq 1
      end
    end

    it "does not select a new feed while the subscribe request fetches it" do
      SpecFeeds.with_fixtures do |server|
        user = SpecAccounts.create_user("user@example.test")
        slow = server.url("/slow?ms=500&to=#{URI.encode_www_form(server.url("/feeds/atom.xml"))}")
        done = Channel(Feeds::Subscription | Array(Fetching::Discovery::Found)).new(1)
        spawn { done.send(Feeds::Subscribe.call(user, slow)) }
        wait_until { server.max_concurrency_for("/slow") == 1 }
        Worker.new.tick.should be_empty
        done.receive
        Worker.new.tick.should be_empty # fetched by the request, due in 30 minutes
        server.request_count("/feeds/atom.xml").should eq 1
      end
    end

    it "does not claim a feed whose last subscriber left after the selection" do
      feed = due_feed("https://a.test/feed")
      id = feed.pk!.as(Int64)
      Feeds::Queries.due_feeds(Time.utc, Worker::BATCH).map(&.[0]).should eq [id]
      Feeds::Subscription.filter(feed: feed).delete
      Worker.claim(id).should be_nil
    end

    it "writes nothing when its claim expired and another worker took the feed over" do
      SpecFeeds.with_fixtures do |server|
        now = Time.utc
        feed = due_feed(server.url("/feeds/atom.xml"), next_fetch_at: now - 1.hour)
        id = feed.pk!.as(Int64)
        lease = Worker.claim(id, now - Worker::LOCK - 1.second).not_nil! # expired by now
        Worker.claim(id, now).should_not be_nil                          # another worker
        taken = feed.reload.locked_until
        Worker.process(feed, lease, Time.instant + 5.seconds) # the first worker, late
        feed.reload
        feed.locked_until.should eq taken
        feed.last_fetched_at.should be_nil
        feed.entries.count.should eq 0
        server.request_count("/feeds/atom.xml").should eq 1
      end
    end

    it "locks each feed right before its own fetch, not the whole batch" do
      SpecFeeds.with_fixtures do |server|
        feeds = %w(atom.xml rss2.xml).map { |name| due_feed(server.url("/feeds/#{name}")) }
        locked = [] of Array(Int64)
        Fetching::SafeHTTP.dialer = ->(address : Socket::IPAddress, timeout : Time::Span) do
          locked << Feeds::Feed.filter(locked_until__gt: Time.utc).order(:id).pluck(:id).map(&.[0].as(Int64))
          Fetching::SafeHTTP::DIALER.call(address, timeout)
        end
        Worker.new.tick.sort.should eq feeds.map(&.pk!.as(Int64))
        locked.sort.should eq feeds.map { |feed| [feed.pk!.as(Int64)] }
        Feeds::Feed.filter(locked_until__gt: Time.utc).exists?.should be_false
      end
    end

    it "never sends two requests to one host at a time" do
      SpecFeeds.with_fixtures do |server|
        Fetching::SafeHTTP.resolver = ->(host : String) { host.in?("a.test", "b.test") ? ["127.0.0.1"] : [] of String }
        %w(a b).each { |host| 3.times { |n| due_feed("http://#{host}.test:#{server.port}/slow?ms=300&n=#{n}") } }
        Worker.new(concurrency: 4).tick.size.should eq 6
        server.request_count("/slow").should eq 6
        server.max_concurrency_for_host("a.test:#{server.port}").should eq 1
        server.max_concurrency_for_host("b.test:#{server.port}").should eq 1
        server.max_concurrency_for("/slow").should eq 2 # the two hosts in parallel
      end
    end

    it "returns only when its fetches are done, so the next tick cannot overlap them" do
      SpecFeeds.with_fixtures do |server|
        Fetching::SafeHTTP.resolver = ->(host : String) { host == "a.test" ? ["127.0.0.1"] : [] of String }
        2.times { |n| due_feed("http://a.test:#{server.port}/slow?ms=300&n=#{n}") }
        started = Time.instant
        Worker.new.tick.size.should eq 2
        (Time.instant - started).should be >= 600.milliseconds
        server.request_count("/slow").should eq 2
        server.max_concurrency_for_host("a.test:#{server.port}").should eq 1
        Feeds::Feed.filter(locked_until__gt: Time.utc).exists?.should be_false
      end
    end
  end

  describe "outcomes (ADR-0008)" do
    it "resets the failures and waits the base interval after a parsable feed" do
      SpecFeeds.with_fixtures do |server|
        feed, started = outcome(server.url("/feeds/atom.xml"), failures: 3, last_error: "timeout")
        feed.failure_count.should eq 0
        feed.last_error.should be_nil
        feed.last_success_at.not_nil!.should be_close(started, 5.seconds)
        feed.last_parsed_at.should_not be_nil
        (feed.next_fetch_at!.not_nil! - started).should be_close(BASE, 5.seconds)
      end
    end

    it "sends If-None-Match and If-Modified-Since and handles a 304 as a success without entries" do
      SpecFeeds.with_fixtures do |server|
        feed, _ = outcome(server.url("/etag/feeds/atom.xml"))
        feed.etag.not_nil!.should start_with %(")
        feed.last_modified.should_not be_nil
        parsed_at = feed.last_parsed_at
        Feeds::Feed.filter(pk: feed.pk).update(failure_count: 2, last_error: "timeout")
        started = Time.utc
        Worker.process(feed.reload, feed.locked_until!, Time.instant + 5.seconds)
        headers = server.headers_for("/etag/feeds/atom.xml").not_nil!
        headers["If-None-Match"].should eq feed.etag
        headers["If-Modified-Since"].should eq feed.last_modified
        feed.reload
        feed.failure_count.should eq 0
        feed.last_error.should be_nil
        feed.last_success_at.not_nil!.should be_close(started, 5.seconds)
        (feed.next_fetch_at!.not_nil! - started).should be_close(BASE, 5.seconds)
        feed.last_parsed_at.should eq parsed_at # the server answered 304: nothing parsed
        feed.entries.count.should eq 2
        server.request_count("/etag/feeds/atom.xml").should eq 2
      end
    end

    it "counts a parsable feed with a status other than 200 as a failure" do
      SpecFeeds.with_fixtures do |server|
        feed, started = outcome(server.url("/status/206?file=feeds/atom.xml"))
        expect_failure(feed, started, "http-206", 1)
        feed.entries.count.should eq 0
      end
    end

    it "backs off on every kind of failure" do
      SpecFeeds.with_fixtures do |server|
        {"/status/500" => "http-500", "/status/503" => "http-503", "/status/403" => "http-403",
         "/status/404" => "http-404", "/text/utf8.txt" => "not-a-feed", "/big?bytes=6000000" => "too-large"}.each do |path, error|
          feed, started = outcome(server.url(path))
          expect_failure(feed, started, error, 1)
        end
        feed, started = outcome("http://nowhere.test/feed", failures: 2)
        expect_failure(feed, started, "dns", 3)
        feed, started = outcome(server.url("/slow?ms=3000"), deadline: 300.milliseconds)
        expect_failure(feed, started, "timeout", 1)
        feed, started = outcome("https://127.0.0.1:#{server.port}/feeds/atom.xml")
        expect_failure(feed, started, "tls", 1)
        feed, started = outcome(server.url("/status/502"), failures: 10) # 30 min × 2^11 > 24 h
        expect_failure(feed, started, "http-502", 11)
        Fetching::SafeHTTP.dialer = ->(address : Socket::IPAddress, timeout : Time::Span) { raise Socket::ConnectError.new("refused") }
        feed, started = outcome(server.url("/feeds/rss2.xml"), failures: 10)
        expect_failure(feed, started, "connect", 11)
      end
    end

    it "waits for Retry-After of a 429 or 503 when it is later, at most 24 h" do
      SpecFeeds.with_fixtures do |server|
        feed, started = outcome(server.url("/retry-after?status=429&seconds=7200"))
        feed.last_error.should eq "http-429"
        feed.failure_count.should eq 1
        (feed.next_fetch_at!.not_nil! - started).should be_close(2.hours, 5.seconds)

        feed, started = outcome(server.url("/retry-after?status=503&seconds=60"))
        expect_failure(feed, started, "http-503", 1) # the back-off is later

        feed, started = outcome(server.url("/retry-after?status=503&seconds=500000"))
        (feed.next_fetch_at!.not_nil! - started).should be_close(24.hours, 5.seconds)

        date = HTTP.format_time(Time.utc + 3.hours)
        feed, started = outcome(server.url("/retry-after?status=429&seconds=#{URI.encode_www_form(date)}"))
        (feed.next_fetch_at!.not_nil! - started).should be_close(3.hours, 5.seconds)

        feed, started = outcome(server.url("/retry-after?status=500&seconds=7200"))
        expect_failure(feed, started, "http-500", 1) # only 429 and 503 count
      end
    end

    it "deactivates a feed on 410 and fetches it no more" do
      SpecFeeds.with_fixtures do |server|
        feed = due_feed(server.url("/status/410"))
        Worker.new.tick.should eq [feed.pk]
        feed.reload
        feed.active?.should be_false
        feed.last_error.should eq "gone"
        feed.failure_count.should eq 1
        Feeds::Feed.filter(pk: feed.pk).update(next_fetch_at: Time.utc - 1.minute)
        Worker.new.tick.should be_empty
        server.request_count("/status/410").should eq 1
      end
    end

    it "moves the feed on 301 and 308, not on 302 and 307, nor onto another feed's URL" do
      SpecFeeds.with_fixtures do |server|
        target = server.url("/feeds/atom.xml")
        %w(301 308 302 307).each do |code|
          url = server.url("/redirect/#{code}?to=#{URI.encode_www_form(target)}")
          feed, _ = outcome(url)
          feed.failure_count.should eq 0
          if code.in?("301", "308")
            feed.url.should eq target
            feed.url_key.should eq Feeds::FeedURL.key(target)
            Feeds::Feed.filter(pk: feed.pk).delete # free the target for the next code
          else
            feed.url.should eq url
          end
        end
        SpecFeeds.feed(target)
        feed, _ = outcome(server.url("/redirect/301?to=#{URI.encode_www_form(target)}&taken=1"))
        feed.url.should_not eq target
        feed.failure_count.should eq 0
      end
    end

    it "moves the URL on a permanent redirect that keeps the url_key" do
      SpecFeeds.with_fixtures do |server|
        url = server.url("/slash/feeds/atom.xml")
        feed, _ = outcome(url)
        feed.failure_count.should eq 0
        feed.url.should eq "#{url}/"
        feed.url_key.should eq Feeds::FeedURL.key(url)
      end
    end

    it "records the success and releases the lock when another feed takes the new URL during the move" do
      SpecFeeds.with_fixtures do |server|
        target = server.url("/feeds/atom.xml")
        url = server.url("/redirect/301?to=#{URI.encode_www_form(target)}")
        SpecInterleave.at(:feed_moving) { SpecFeeds.feed(target) unless Feeds::Feed.filter(url_key: Feeds::FeedURL.key(target)).exists? }
        feed, started = outcome(url)
        feed.url.should eq url
        feed.failure_count.should eq 0
        feed.last_success_at.not_nil!.should be_close(started, 5.seconds)
        feed.locked_until.should eq Feeds::Feed::EPOCH
      end
    end
  end

  it "runs the loop in the web process unless HEDGEROW_WORKER=external" do
    SpecFeeds.with_fixtures do |server|
      due_feed(server.url("/feeds/atom.xml"))
      settings = Hedgerow::Settings.new
      settings.worker = "external"
      Worker.start(settings).should be_nil
      sleep 200.milliseconds
      server.request_count("/feeds/atom.xml").should eq 0

      settings.worker = "inline"
      worker = Worker.start(settings).not_nil!
      wait_until { server.request_count("/feeds/atom.xml") == 1 }
      worker.stop.should be_true
    end
  end

  it "stops: the fetch in flight ends and releases its claim, nothing more is claimed" do
    SpecFeeds.with_fixtures do |server|
      Fetching::SafeHTTP.resolver = ->(host : String) { host == "a.test" ? ["127.0.0.1"] : [] of String }
      feeds = (1..2).map { |n| due_feed("http://a.test:#{server.port}/slow?ms=500&n=#{n}") }
      worker = Worker.new
      ended = Channel(Nil).new(1)
      spawn do
        worker.run
        ended.send(nil)
      end
      wait_until { server.request_count("/slow") == 1 }
      worker.stop.should be_true
      select
      when ended.receive
      when timeout(1.second) then raise "run did not return"
      end
      server.request_count("/slow").should eq 1
      fetched, waiting = feeds.map(&.reload)
      fetched.last_fetched_at.should_not be_nil
      fetched.locked_until.should eq Feeds::Feed::EPOCH
      waiting.last_fetched_at.should be_nil
      waiting.locked_until.should eq Feeds::Feed::EPOCH
    end
  end
end
