require "./fixture_server"

# Feed rows and a fixture server for the feed specs.
module SpecFeeds
  def self.with_fixtures(&)
    server = HedgerowTest::FixtureServer.new.start
    Fetching::SafeHTTP.allow_loopback_for_specs!(server.port)
    yield server
  ensure
    server.try &.close
  end

  def self.feed(url : String = "https://example.test/feed.xml", **values) : Feeds::Feed
    normalized = Feeds::FeedURL.normalize(url).not_nil!
    Feeds::Feed.create!(**{title: "Example"}.merge(values).merge(url: normalized, url_key: Feeds::FeedURL.key(normalized)))
  end

  def self.subscribe(user : Accounts::User, feed : Feeds::Feed, **values) : Feeds::Subscription
    Feeds::Subscription.create!(**values, user: user, feed: feed)
  end

  def self.entry(feed : Feeds::Feed, guid : String, published_at : Time = Time.utc, **values) : Feeds::Entry
    Feeds::Entry.create!(**{title: guid, summary_text: "", content_hash: "x", last_seen_at: Time.utc}.merge(values)
      .merge(feed: feed, guid: guid, published_at: Time.unix(published_at.to_unix)))
  end

  def self.user_entry(user : Accounts::User, entry : Feeds::Entry, **values) : Feeds::UserEntry
    Feeds::UserEntry.create!(**values, user: user, entry: entry, feed_id: entry.feed_id, published_at: entry.published_at!)
  end

  def self.rss(items : String, title : String = "Spec Feed") : Fetching::FeedParser::Feed
    Fetching::FeedParser.parse(%(<?xml version="1.0"?><rss version="2.0"><channel><title>#{title}</title>) +
                               %(<link>https://example.test/</link>#{items}</channel></rss>), URI.parse("https://example.test/feed.xml"))
  end

  def self.item(guid : String, title : String = guid, date : Time? = Time.utc(2026, 11, 1), body : String = "<p>#{guid}</p>") : String
    published = date.try { |d| "<pubDate>#{HTTP.format_time(d)}</pubDate>" }
    %(<item><guid isPermaLink="false">#{guid}</guid><title>#{title}</title>#{published}<description>#{HTML.escape(body)}</description></item>)
  end

  # Runs *block* in a fiber per item and waits for all of them.
  def self.concurrently(items : Array(T), &block : T -> U) : Array(U) forall T, U
    channels = items.map do |item|
      channel = Channel(U | Exception).new(1)
      spawn do
        channel.send(begin
          block.call(item)
        rescue error
          error
        end)
      end
      channel
    end
    channels.map do |channel|
      result = channel.receive
      raise result if result.is_a?(Exception)
      result
    end
  end
end
