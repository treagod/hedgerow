require "../../spec_helper"

describe Feeds::Ingest do
  it "creates one user_entries row per subscriber, with the entry's feed_id and published_at" do
    ada = SpecAccounts.create_user("ada@example.test")
    bob = SpecAccounts.create_user("bob@example.test")
    eve = SpecAccounts.create_user("eve@example.test")
    feed = SpecFeeds.feed
    SpecFeeds.subscribe(ada, feed)
    SpecFeeds.subscribe(bob, feed)
    SpecFeeds.subscribe(eve, SpecFeeds.feed("https://other.test/feed"))

    Feeds::Ingest.store(feed, SpecFeeds.rss(SpecFeeds.item("a", date: Time.utc(2026, 11, 1, 8)) + SpecFeeds.item("b", date: Time.utc(2026, 11, 2, 9))))
    feed.entries.count.should eq 2
    {ada => 2, bob => 2, eve => 0}.each { |user, count| user.user_entries.count.should eq count }
    Feeds::UserEntry.all.each do |row|
      entry = row.entry!
      row.feed_id.should eq entry.feed_id
      row.published_at.should eq entry.published_at
      row.read?.should be_false
    end
    feed.entries.get!(guid: "b").published_at.should eq Time.utc(2026, 11, 2, 9)
  end

  it "updates an entry whose content changed and leaves read and star state and published_at alone" do
    user = SpecAccounts.create_user("user@example.test")
    feed = SpecFeeds.feed
    SpecFeeds.subscribe(user, feed)
    Feeds::Ingest.store(feed, SpecFeeds.rss(SpecFeeds.item("a", title: "Old", date: Time.utc(2026, 11, 1))))
    row = user.user_entries.get!
    row.mark_read!
    row.star!
    state = {row.reload.starred_at, row.updated_at}

    Feeds::Ingest.store(feed, SpecFeeds.rss(SpecFeeds.item("a", title: "New", date: Time.utc(2026, 11, 5), body: "<p>changed</p>")))
    entry = feed.entries.get!(guid: "a")
    entry.title.should eq "New"
    entry.content_html.not_nil!.should contain "changed"
    entry.published_at.should eq Time.utc(2026, 11, 1) # a changed date in the feed changes nothing
    user.user_entries.count.should eq 1
    row.reload
    row.read?.should be_true
    row.starred?.should be_true
    row.published_at.should eq Time.utc(2026, 11, 1)
    {row.starred_at, row.updated_at}.should eq state # the sync cursor does not move (ADR-0018)
  end

  it "sanitizes again when only the base URL of relative links changed" do
    feed = SpecFeeds.feed
    document = ->(site : String) do
      Fetching::FeedParser.parse(%(<?xml version="1.0"?><rss version="2.0"><channel><title>T</title><link>#{site}</link>) +
                                 %(<item><guid isPermaLink="false">g</guid><title>t</title><description>#{HTML.escape(%(<a href="post">x</a>))}</description></item>) +
                                 %(</channel></rss>), URI.parse("https://feeds.test/feed.xml"))
    end
    Feeds::Ingest.store(feed, document.call("https://a.test/"))
    feed.entries.get!.content_html.not_nil!.should contain %(href="https://a.test/post")
    Feeds::Ingest.store(feed, document.call("https://b.test/"))
    feed.entries.get!.content_html.not_nil!.should contain %(href="https://b.test/post")
  end

  it "dates entries without a date or with a future date at first sight" do
    feed = SpecFeeds.feed
    now = Time.utc(2026, 11, 23, 12, 0, 0, nanosecond: 500_000_000)
    Feeds::Ingest.store(feed, SpecFeeds.rss(SpecFeeds.item("none", date: nil) + SpecFeeds.item("future", date: Time.utc(2030, 1, 1))), now)
    feed.entries.get!(guid: "none").published_at.should eq Time.utc(2026, 11, 23, 12)
    feed.entries.get!(guid: "future").published_at.should eq Time.utc(2026, 11, 23, 12)
  end

  it "stores a guid over 512 characters as sha256:<hex>" do
    feed = SpecFeeds.feed
    long = "g" * 513
    Feeds::Ingest.store(feed, SpecFeeds.rss(SpecFeeds.item(long)))
    feed.entries.get!.guid.should eq "sha256:#{Digest::SHA256.hexdigest(long)}"
  end

  it "sanitizes the content" do
    feed = SpecFeeds.feed
    Feeds::Ingest.store(feed, SpecFeeds.rss(SpecFeeds.item("a", body: %(<p onclick="x()">Hi<script>alert(1)</script></p>))))
    entry = feed.entries.get!
    html = entry.content_html.not_nil!
    html.should contain "Hi"
    html.should_not contain "script"
    html.should_not contain "onclick"
    entry.summary_text.should eq "Hi"
  end

  it "stores the newest 200 items of a document, not the 201st" do
    feed = SpecFeeds.feed
    items = (1..201).map { |n| SpecFeeds.item("i#{n}", date: Time.utc(2026, 1, 1) + n.hours) }
    Feeds::Ingest.store(feed, SpecFeeds.rss(items.join))
    feed.entries.count.should eq 200
    feed.entries.filter(guid: "i1").exists?.should be_false
  end

  it "sets last_seen_at for every entry in the document and the feed's last_parsed_at" do
    feed = SpecFeeds.feed
    first = Time.utc(2026, 11, 20)
    Feeds::Ingest.store(feed, SpecFeeds.rss(SpecFeeds.item("a") + SpecFeeds.item("b")), first)
    later = Time.utc(2026, 11, 21)
    Feeds::Ingest.store(feed, SpecFeeds.rss(SpecFeeds.item("a")), later)
    feed.entries.get!(guid: "a").last_seen_at.should eq later
    feed.entries.get!(guid: "b").last_seen_at.should eq first
    feed.reload.last_parsed_at.should eq later
    feed.title.should eq "Spec Feed"
  end

  it "clears a subscription title equal to the first fetched feed title" do
    ada = SpecAccounts.create_user("ada@example.test")
    bob = SpecAccounts.create_user("bob@example.test")
    feed = SpecFeeds.feed(title: "example.test")
    same = SpecFeeds.subscribe(ada, feed, title: "Spec Feed")
    own = SpecFeeds.subscribe(bob, feed, title: "My name")
    Feeds::Ingest.store(feed, SpecFeeds.rss(SpecFeeds.item("a")))
    same.reload.title.should be_nil
    own.reload.title.should eq "My name"

    # Only on the first parse: a user who names it like the feed later keeps that.
    Feeds::Subscription.filter(pk: same.pk).update(title: "Spec Feed")
    Feeds::Ingest.store(feed, SpecFeeds.rss(SpecFeeds.item("b")))
    same.reload.title.should eq "Spec Feed"
  end

  it "backfills a new subscriber with the 50 newest entries, the newest 10 unread" do
    feed = SpecFeeds.feed
    Feeds::Ingest.store(feed, SpecFeeds.rss((1..60).map { |n| SpecFeeds.item("i#{n}", date: Time.utc(2026, 1, 1) + n.hours) }.join))
    user = SpecAccounts.create_user("user@example.test")
    Feeds::Ingest.backfill(user.pk!.as(Int64), feed.pk!.as(Int64), Time.utc)
    rows = user.user_entries.order("-published_at").to_a
    rows.size.should eq 50
    rows.first(10).map(&.read?).uniq.should eq [false]
    rows[10..].map(&.read?).uniq.should eq [true]
    rows.first.entry!.guid.should eq "i60"
    rows.last.entry!.guid.should eq "i11"
    rows.each { |row| row.published_at.should eq row.entry!.published_at }
  end
end
