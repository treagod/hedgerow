module Feeds
  # Adding a feed (ADR-0007, ADR-0027): fetch first, with one 10 s deadline, then one short
  # transaction. A feed already known by its `url_key` is not fetched again, except a gone one.
  module Subscribe
    DEADLINE = 10.seconds

    # The message is for the user; *key* names it in the locale files.
    class Error < Exception
      getter key : String

      def initialize(@key : String, message : String? = nil)
        super(message || I18n.t(key))
      end
    end

    # The subscription, or the feeds discovery found when there are several to choose from.
    def self.call(user : Accounts::User, input : String) : Subscription | Array(Fetching::Discovery::Found)
      raw = input.strip
      raw = "https://#{raw}" unless raw.includes?("://")
      url = FeedURL.normalize(raw) || raise Error.new("feeds.subscribe.invalid")
      # A full user learns it before anything is fetched; `reserve!` holds the limit when writing.
      raise limit_error if user.subscriptions.count >= Hedgerow.settings.max_subscriptions

      if feed = Feed.get(url_key: FeedURL.key(url))
        return subscribe(user, feed)
      end
      found = discover(url)
      found.size > 1 ? found : add(user, found.first)
    end

    # The user's lock and the room left under the subscription limit (ADR-0027): the first statement
    # of every transaction that adds subscriptions, so two requests at once cannot pass the limit.
    def self.reserve(user_id : Int64) : Int32
      Queries.lock_user(user_id)
      Hedgerow.settings.max_subscriptions - Subscription.filter(user_id: user_id).count.to_i
    end

    # Subscribes the user to the feed and copies its 50 newest entries (ADR-0006); false when the
    # subscription exists already. Joins the caller's transaction, which holds the user's lock.
    def self.add_subscription(user_id : Int64, feed_id : Int64, now : Time, folder_id : Int64? = nil, title : String? = nil) : Bool
      added = false
      Feed.transaction do
        # One writer per feed: an ingest either sees this subscription or its entries are copied.
        Queries.lock_feed(feed_id)
        added = Queries.insert_subscription(user_id, feed_id, folder_id, title, now)
        Ingest.backfill(user_id, feed_id, now) if added
        Hedgerow::Checkpoint.reach(:subscription_written)
      end
      added
    end

    private def self.discover(url : String) : Array(Fetching::Discovery::Found)
      Fetching::Discovery.find(url, Time.instant + DEADLINE)
    rescue error : Fetching::Discovery::Error
      case error.kind
      when "blocked"               then raise Error.new("feeds.subscribe.blocked") # one text for every blocked address
      when "dns", "connect", "tls" then raise Error.new("feeds.subscribe.unreachable")
      else                              raise Error.new(error.key, error.message)
      end
    end

    # A feed discovery just fetched: stored with its entries and the subscription in one transaction.
    private def self.add(user : Accounts::User, found : Fetching::Discovery::Found) : Subscription
      url = FeedURL.normalize(found.url) || raise Error.new("feeds.subscribe.invalid")
      key = FeedURL.key(url)
      if feed = Feed.get(url_key: key)
        return subscribe(user, feed)
      end

      Hedgerow::Checkpoint.reach(:subscribe_fetched)
      now = Time.utc
      rows = Ingest.prepare(found.feed, now) # sanitizing is CPU work, done before the transaction
      title = found.feed.title.strip.presence.try(&.[0, 255]) || URI.parse(url).host.to_s
      user_id = user.pk!.as(Int64)
      Hedgerow::DB::Dialect.retry_busy do
        Feed.transaction do
          reserve!(user_id)
          # Two requests for one new URL both fetch; the second insert meets the first row and uses it.
          inserted = Queries.insert_feed(url, key, title, now + Hedgerow.settings.fetch_interval_minutes.minutes, now)
          feed = Feed.get!(url_key: key)
          if inserted
            etag, last_modified = Fetching::Worker.validators(found.headers)
            feed.update_columns(last_fetched_at: now, last_success_at: now, etag: etag, last_modified: last_modified)
            Ingest.write(feed, found.feed, rows, now, joining: "auto") # the new subscription's default
          end
          add_subscription(user_id, feed.pk!.as(Int64), now)
        end
      end
      user.subscriptions.get!(feed__url_key: key)
    end

    private def self.subscribe(user : Accounts::User, feed : Feed) : Subscription
      refetch(user, feed) unless feed.active?
      user_id = user.pk!.as(Int64)
      Hedgerow::DB::Dialect.retry_busy do
        Feed.transaction do
          reserve!(user_id)
          add_subscription(user_id, feed.pk!.as(Int64), Time.utc)
        end
      end
      user.subscriptions.get!(feed: feed)
    end

    private def self.reserve!(user_id : Int64) : Nil
      raise limit_error if reserve(user_id) <= 0
    end

    private def self.limit_error : Error
      max = Hedgerow.settings.max_subscriptions
      Error.new("feeds.subscribe.limit", I18n.t("feeds.subscribe.limit", max: max))
    end

    # A gone feed is fetched inside the request like a new one: on success it is active again for
    # everyone, otherwise nothing is created (ADR-0027). It is claimed like the worker does, without
    # the due check and only while it is still gone.
    private def self.refetch(user : Accounts::User, feed : Feed) : Nil
      now = Time.utc
      Hedgerow::Checkpoint.reach(:refetch_claiming)
      lease = Fetching::Worker.lease(now)
      if Feed.filter(pk: feed.pk, active: false, locked_until__lte: now).update(locked_until: lease) == 1
        Fetching::Worker.process(feed, lease, Time.instant + DEADLINE)
      end
      feed.reload # another request may have brought it back meanwhile
      return if feed.active?

      since = feed.last_fetched_at || feed.updated_at!
      date = Hedgerow::Dates.absolute(since, Time::Location.load(user.time_zone!))
      raise Error.new("feeds.subscribe.gone", I18n.t("feeds.subscribe.gone", date: date))
    end
  end

  # Leaving a feed (ADR-0006): starred rows stay, read, everything else of that feed goes.
  module Unsubscribe
    def self.call(user : Accounts::User, subscription : Subscription) : Nil
      # Scoped by the signed-in user's id: Marten deletes no rows through a relation (a join).
      user_id = user.pk!.as(Int64)
      rows = UserEntry.filter(user_id: user_id, feed_id: subscription.feed_id)
      Hedgerow::DB::Dialect.retry_busy do
        Feed.transaction do
          # One writer per feed: no ingest adds a row of this feed while the user leaves it.
          Queries.lock_feed(subscription.feed_id!.as(Int64))
          rows.filter(starred: false).delete(raw: true)
          UserEntry.mark_all_read!(rows)
          Subscription.filter(user_id: user_id, pk: subscription.pk).delete(raw: true)
          Hedgerow::Checkpoint.reach(:unsubscribe_written)
        end
      end
    end
  end
end
