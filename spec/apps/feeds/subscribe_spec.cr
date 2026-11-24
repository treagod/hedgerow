require "../../spec_helper"

private def subscribe(user : Accounts::User, url : String) : Feeds::Subscription
  Feeds::Subscribe.call(user, url).as(Feeds::Subscription)
end

private def expect_subscribe_error(key : String, &) : Feeds::Subscribe::Error
  error = expect_raises(Feeds::Subscribe::Error) { yield }
  error.key.should eq key
  error
end

describe Feeds::Subscribe do
  it "subscribes by feed URL and by site URL" do
    SpecFeeds.with_fixtures do |server|
      user = SpecAccounts.create_user("user@example.test")
      by_feed = subscribe(user, server.url("/feeds/atom.xml"))
      by_feed.feed!.url.should eq server.url("/feeds/atom.xml")
      by_feed.feed!.title.should eq "Hedgerow Test Feed"
      by_feed.feed!.last_success_at.should_not be_nil
      user.user_entries.filter(feed_id: by_feed.feed_id).count.should eq 2

      by_site = subscribe(user, server.url("/discovery/anchors.html"))
      by_site.feed!.url.should eq server.url("/feeds/rss1.rdf")
      user.subscriptions.count.should eq 2
    end
  end

  it "offers a choice when discovery finds several feeds and creates nothing yet" do
    SpecFeeds.with_fixtures do |server|
      user = SpecAccounts.create_user("user@example.test")
      found = Feeds::Subscribe.call(user, server.url("/discovery/link.html")).as(Array(Fetching::Discovery::Found))
      found.map(&.url).should eq [server.url("/feeds/rss2.xml"), server.url("/feeds/atom.xml")]
      Feeds::Feed.all.count.should eq 0
    end
  end

  it "gives two spellings of one URL one feed row and one fetch" do
    SpecFeeds.with_fixtures do |server|
      ada = SpecAccounts.create_user("ada@example.test")
      bob = SpecAccounts.create_user("bob@example.test")
      subscribe(ada, server.url("/feeds/atom.xml"))
      subscribe(bob, "HTTP://127.0.0.1:#{server.port}/feeds/atom.xml#top")
      Feeds::Feed.all.count.should eq 1
      server.request_count("/feeds/atom.xml").should eq 1
      bob.user_entries.count.should eq 2
    end
  end

  it "ends two concurrent subscribes to one new URL with one feed row" do
    SpecFeeds.with_fixtures do |server|
      users = %w(ada bob).map { |name| SpecAccounts.create_user("#{name}@example.test") }
      slow = server.url("/slow?ms=500&to=#{URI.encode_www_form(server.url("/feeds/atom.xml"))}")
      SpecFeeds.concurrently(users) { |user| subscribe(user, slow).feed_id }.uniq.size.should eq 1
      server.max_concurrency_for("/slow").should eq 2 # both fetches were in flight at once
      Feeds::Feed.all.count.should eq 1
      Feeds::Entry.all.count.should eq 2
      users.each { |user| user.user_entries.count.should eq 2 }
    end
  end

  it "uses the row of a concurrent subscribe that inserted the new feed first" do
    SpecFeeds.with_fixtures do |server|
      ada, bob = %w(ada bob).map { |name| SpecAccounts.create_user("#{name}@example.test") }
      url = server.url("/feeds/atom.xml")
      # Both fetched and found no row; bob inserts first, ada's insert meets his row (ON CONFLICT).
      SpecInterleave.run(:subscribe_fetched, -> { subscribe(ada, url); nil }, -> { subscribe(bob, url); nil })
      server.request_count("/feeds/atom.xml").should eq 2
      Feeds::Feed.all.count.should eq 1
      Feeds::Entry.all.count.should eq 2
      [ada, bob].each { |user| user.user_entries.all.count.should eq 2 }
    end
  end

  it "has no transaction open while it fetches" do
    SpecFeeds.with_fixtures do |server|
      in_transaction = [] of Bool
      Fetching::SafeHTTP.dialer = ->(address : Socket::IPAddress, timeout : Time::Span) do
        in_transaction << Marten::DB::Connection.default.in_transaction?
        Fetching::SafeHTTP::DIALER.call(address, timeout)
      end
      user = SpecAccounts.create_user("user@example.test")
      subscribe(user, server.url("/discovery/anchors.html"))
      gone = SpecFeeds.feed(server.url("/feeds/atom.xml"), active: false)
      subscribe(user, gone.url!)
      in_transaction.size.should be >= 3
      in_transaction.uniq.should eq [false]
    end
  end

  it "gives a new subscription the 50 newest entries, the newest 10 unread" do
    SpecFeeds.with_fixtures do |server|
      user = SpecAccounts.create_user("user@example.test")
      feed = subscribe(user, server.url("/feeds/many.xml")).feed!
      feed.entries.count.should eq 200
      rows = user.user_entries.order("-published_at", "-entry_id").to_a
      rows.size.should eq 50
      rows.first(10).count(&.read?).should eq 0
      rows[10..].count(&.read?).should eq 40
      newest = feed.entries.order("-published_at", "-id").first(50).map(&.pk)
      rows.map(&.entry_id).should eq newest
    end
  end

  it "keeps starred rows on unsubscribe, read, and their state on resubscribe" do
    SpecFeeds.with_fixtures do |server|
      user = SpecAccounts.create_user("user@example.test")
      subscription = subscribe(user, server.url("/feeds/atom.xml"))
      rows = user.user_entries.order(:id).to_a
      rows.first.star!

      Feeds::Unsubscribe.call(user, subscription)
      user.subscriptions.count.should eq 0
      kept = user.user_entries.all.to_a # .all: the bare relation is memoized with its results
      kept.map(&.pk).should eq [rows.first.pk]
      kept.first.read?.should be_true
      kept.first.starred?.should be_true

      subscribe(user, server.url("/feeds/atom.xml"))
      user.user_entries.count.should eq 2
      again = user.user_entries.get!(pk: rows.first.pk)
      again.read?.should be_true
      again.starred?.should be_true
      user.user_entries.exclude(pk: rows.first.pk).get!.read?.should be_false
    end
  end

  it "fetches a gone feed again and reactivates it" do
    SpecFeeds.with_fixtures do |server|
      feed = SpecFeeds.feed(server.url("/feeds/atom.xml"), active: false, failure_count: 3, last_error: "gone")
      user = SpecAccounts.create_user("user@example.test")
      subscribe(user, server.url("/feeds/atom.xml"))
      feed.reload
      feed.active?.should be_true
      feed.failure_count.should eq 0
      feed.locked_until.should eq Feeds::Feed::EPOCH
      user.user_entries.count.should eq 2
    end
  end

  it "says since when a feed is gone and creates nothing when it still is" do
    SpecFeeds.with_fixtures do |server|
      since = Time.utc(2026, 11, 1, 9, 30)
      feed = SpecFeeds.feed(server.url("/status/410"), active: false, last_fetched_at: since)
      user = SpecAccounts.create_user("user@example.test")
      error = expect_subscribe_error("feeds.subscribe.gone") { subscribe(user, server.url("/status/410")) }
      error.message.should eq "This feed is gone (since #{I18n.l(since, format: :long)})."
      server.request_count("/status/410").should eq 1
      user.subscriptions.count.should eq 0
      feed.reload.active?.should be_false
      feed.last_fetched_at.should eq since
    end
  end

  it "subscribes without fetching to a gone feed that became active again meanwhile" do
    SpecFeeds.with_fixtures do |server|
      user = SpecAccounts.create_user("user@example.test")
      # Reactivated by another request; then either released or claimed by a worker.
      {Feeds::Feed::EPOCH, Time.utc + 5.minutes}.each_with_index do |locked_until, n|
        feed = SpecFeeds.feed(server.url("/feeds/atom.xml?n=#{n}"), active: false, last_error: "gone")
        SpecInterleave.at(:refetch_claiming) { Feeds::Feed.filter(pk: feed.pk).update(active: true, locked_until: locked_until) }
        subscribe(user, feed.url!).feed_id.should eq feed.pk
      end
      server.request_count("/feeds/atom.xml").should eq 0
    end
  end

  it "keeps the validators of the first fetch, so the worker's first poll can get a 304" do
    SpecFeeds.with_fixtures do |server|
      user = SpecAccounts.create_user("user@example.test")
      feed = subscribe(user, server.url("/etag/feeds/atom.xml")).feed!
      feed.etag.not_nil!.should start_with %(")
      feed.last_modified.should_not be_nil
      parsed_at = feed.last_parsed_at
      Feeds::Feed.filter(pk: feed.pk).update(next_fetch_at: Time.utc - 1.minute)
      Fetching::Worker.new.tick.should eq [feed.pk]
      server.headers_for("/etag/feeds/atom.xml").not_nil!["If-None-Match"].should eq feed.etag
      feed.reload.last_parsed_at.should eq parsed_at # 304: nothing parsed
      feed.last_success_at.should_not eq parsed_at
    end
  end

  it "stores the URL it was given after a temporary redirect, the final one after a permanent one" do
    SpecFeeds.with_fixtures do |server|
      user = SpecAccounts.create_user("user@example.test")
      temporary = server.url("/redirect/302?to=#{URI.encode_www_form(server.url("/feeds/atom.xml"))}")
      subscribe(user, temporary).feed!.url.should eq Feeds::FeedURL.normalize(temporary)
      permanent = server.url("/redirect/301?to=#{URI.encode_www_form(server.url("/feeds/rss2.xml"))}")
      subscribe(user, permanent).feed!.url.should eq server.url("/feeds/rss2.xml")
    end
  end

  it "takes no feed from a status other than 200" do
    SpecFeeds.with_fixtures do |server|
      user = SpecAccounts.create_user("user@example.test")
      expect_subscribe_error("fetching.discovery.not_found") { subscribe(user, server.url("/status/206?file=feeds/atom.xml")) }
      Feeds::Feed.all.count.should eq 0
    end
  end

  it "holds the subscription limit" do
    SpecFeeds.with_fixtures do |server|
      max = Hedgerow.settings.max_subscriptions
      Hedgerow.settings.max_subscriptions = 2
      user = SpecAccounts.create_user("user@example.test")
      subscribe(user, server.url("/feeds/atom.xml"))
      subscribe(user, server.url("/feeds/rss2.xml"))
      error = expect_subscribe_error("feeds.subscribe.limit") { subscribe(user, server.url("/feeds/rss1.rdf")) }
      error.message.should eq "You follow 2 feeds, the most this instance allows."
      server.request_count("/feeds/rss1.rdf").should eq 0
      user.subscriptions.count.should eq 2
    ensure
      Hedgerow.settings.max_subscriptions = max.not_nil!
    end
  end

  it "holds the subscription limit for two requests at the same moment" do
    max = Hedgerow.settings.max_subscriptions
    Hedgerow.settings.max_subscriptions = 1
    user = SpecAccounts.create_user("user@example.test")
    feeds = %w(a b).map { |name| SpecFeeds.feed("https://#{name}.test/feed") }
    refused = [] of String
    attempt = ->(feed : Feeds::Feed) do
      -> do
        begin
          Feeds::Subscribe.call(user, feed.url!)
        rescue error : Feeds::Subscribe::Error
          refused << error.key
        end
        nil
      end
    end
    SpecInterleave.run(:subscription_written, attempt.call(feeds[0]), attempt.call(feeds[1]))
    refused.should eq ["feeds.subscribe.limit"]
    user.subscriptions.all.count.should eq 1
  ensure
    Hedgerow.settings.max_subscriptions = max.not_nil!
  end

  it "explains invalid, not-a-feed, unreachable and blocked addresses" do
    SpecFeeds.with_fixtures do |server|
      user = SpecAccounts.create_user("user@example.test")
      expect_subscribe_error("feeds.subscribe.invalid") { subscribe(user, "ftp://example.test/feed") }
      expect_subscribe_error("fetching.discovery.not_found") { subscribe(user, server.url("/text/utf8.txt")) }
        .message.should eq "No feed found at this address."
      expect_subscribe_error("feeds.subscribe.unreachable") { subscribe(user, "nowhere.test") }
        .message.should eq "The site could not be reached."

      Fetching::SafeHTTP.resolver = ->(host : String) { host.ends_with?("intranet.test") ? ["192.168.1.10"] : [] of String }
      messages = ["http://10.0.0.1/feed", "http://169.254.169.254/latest/meta-data/", "http://[::1]/",
                  "http://intranet.test/feed", "http://127.0.0.1:#{server.port + 1}/feed"].map do |url|
        expect_subscribe_error("feeds.subscribe.blocked") { subscribe(user, url) }.message
      end
      messages.uniq.should eq ["This address cannot be used."]
      Feeds::Feed.all.count.should eq 0
    end
  end
end

# PostgreSQL runs READ COMMITTED: without one writer per feed, a fan-out and a backfill (or an
# unsubscribe) each miss the other's uncommitted rows. SQLite serializes every write anyway.
describe "Writers of one feed" do
  it "gives a new subscriber an entry ingested while it subscribes, whichever commits first" do
    {:ingest_entries_written, :subscription_written}.each do |first|
      user = SpecAccounts.create_user("#{first}@example.test")
      feed = SpecFeeds.feed("https://#{first}.test/feed")
      Feeds::Ingest.store(feed, SpecFeeds.rss(SpecFeeds.item("a")))
      ingest = -> { Hedgerow::DB::Dialect.retry_busy { Feeds::Ingest.store(feed, SpecFeeds.rss(SpecFeeds.item("a") + SpecFeeds.item("b"))) }; nil }
      subscribe = -> { Feeds::Subscribe.call(user, feed.url!); nil }
      first == :ingest_entries_written ? SpecInterleave.run(first, ingest, subscribe) : SpecInterleave.run(first, subscribe, ingest)
      user.user_entries.all.map(&.entry!.guid!).sort.should eq %w(a b)
    end
  end

  it "leaves no row of an entry ingested while the user unsubscribes, whichever commits first" do
    {:ingest_entries_written, :unsubscribe_written}.each do |first|
      user = SpecAccounts.create_user("#{first}@example.test")
      feed = SpecFeeds.feed("https://#{first}.test/feed")
      subscription = SpecFeeds.subscribe(user, feed)
      Feeds::Ingest.store(feed, SpecFeeds.rss(SpecFeeds.item("a")))
      ingest = -> { Hedgerow::DB::Dialect.retry_busy { Feeds::Ingest.store(feed, SpecFeeds.rss(SpecFeeds.item("a") + SpecFeeds.item("b"))) }; nil }
      unsubscribe = -> { Feeds::Unsubscribe.call(user, subscription); nil }
      first == :ingest_entries_written ? SpecInterleave.run(first, ingest, unsubscribe) : SpecInterleave.run(first, unsubscribe, ingest)
      user.user_entries.all.count.should eq 0
    end
  end
end
