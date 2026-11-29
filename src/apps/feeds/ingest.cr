require "digest/sha256"

module Feeds
  # Stores a parsed feed document (ADR-0006, ADR-0025). The only code that writes the copies of
  # `feed_id` and `published_at` in `user_entries`.
  module Ingest
    NEW_UNREAD = 10 # a new subscription: the newest 10 unread …
    NEW_READ   = 40 # … and the next 40 read (ADR-0025)

    # One entry of the document, sanitized and ready to write.
    # *text_length* is the content's plain text, for ADR-0012's `auto` rule.
    record Row, guid : String, url : String?, title : String, author : String?, content_html : String?,
      summary_text : String, image_url : String?, content_hash : String, published_at : Time, text_length : Int32

    # The claim of the worker that fetched this document expired and another worker took the feed
    # (ADR-0007): nothing is written.
    class LeaseLost < Exception
    end

    # Fetch path of the worker: sanitizes only new and changed entries, then writes. With *lease*,
    # only while the worker's claim holds.
    def self.store(feed : Feed, parsed : Fetching::FeedParser::Feed, now : Time = Time.utc, lease : Time? = nil) : Nil
      guids = parsed.entries.map(&.guid)
      known = feed.entries.filter(guid__in: guids).pluck(:guid, :content_hash).to_h { |r| {r[0].as(String), r[1].as(String)} }
      write(feed, parsed, prepare(parsed, now, known), now, lease)
    end

    # The rows to write for the entries whose content hash differs from *known* (guid => hash).
    # CPU only, so callers run it before they open a transaction.
    def self.prepare(parsed : Fetching::FeedParser::Feed, now : Time, known = {} of String => String) : Array(Row)
      first_sight = Time.unix(now.to_unix)
      parsed.entries.uniq(&.guid).compact_map do |entry|
        # The base URL too: relative links in the stored content were resolved against it.
        hash = Digest::SHA256.hexdigest([entry.title, entry.url, entry.author, entry.content_html, entry.summary,
                                         entry.image_url, entry.base_url].join('\0'))
        next if known[entry.guid]? == hash

        html = entry.content_html.presence || entry.summary.presence
        content = begin
          html.try { |h| Fetching::Sanitizer.clean(h, entry.base_url).presence }
        rescue Fetching::Sanitizer::Refused
          nil
        end
        published = entry.published_at.try { |t| Time.unix(t.to_unix) }
        published = first_sight if published.nil? || published > first_sight
        Row.new(guid: entry.guid, url: fit(entry.url), title: entry.title[0, 1000], author: entry.author.try(&.[0, 255]),
          content_html: content, summary_text: Fetching::Sanitizer.summary(entry.summary.presence || html || ""),
          image_url: fit(entry.image_url), content_hash: hash, published_at: published,
          text_length: Fetching::Sanitizer.text(content || "").size)
      end
    end

    # Writes *rows* and the feed's metadata in one transaction (it joins the caller's, if any).
    # *joining* is the `full_text` of a subscription the caller adds after this write. An entry the
    # subscriptions want extracted (ADR-0012) is `pending`: a new one at once, a changed one at most
    # once per 24 h, with its stored text kept until a new one replaces it (ADR-0007).
    def self.write(feed : Feed, parsed : Fetching::FeedParser::Feed, rows : Array(Row), now : Time, lease : Time? = nil,
                   joining : String? = nil) : Nil
      title = parsed.title.strip.presence.try(&.[0, 255]) || feed.title!
      first_parse = feed.last_parsed_at.nil?
      Feed.transaction do
        # One writer per feed: a subscription committed meanwhile gets the new entries by fan-out,
        # one that commits later copies them (ADR-0006).
        raise LeaseLost.new unless Queries.lock_feed(feed.pk!.as(Int64), lease)
        existing = feed.entries.filter(guid__in: rows.map(&.guid)).pluck(:guid, :id).to_h { |r| {r[0].as(String), r[1].as(Int64)} }
        modes = Subscription.filter(feed: feed).pluck(:full_text).map(&.[0].as(String))
        modes << joining if joining
        fresh = [] of Entry
        rows.each do |row|
          values = {url: row.url, title: row.title, author: row.author, content_html: row.content_html,
                    summary_text: row.summary_text, image_url: row.image_url, content_hash: row.content_hash}
          wanted = Extraction::Pipeline.wanted?(row.url, row.text_length, modes)
          if id = existing[row.guid]?
            # published_at is never changed, so the copies in user_entries stay valid (ADR-0006).
            Entry.filter(pk: id).update(**values, updated_at: now)
            # The claim (`extraction_locked_until`) stays: an extraction running now keeps it. An entry
            # already pending keeps its attempts, so a feed that changes its items on every fetch
            # cannot keep a failing page from ever reaching `failed` (Phase 2.2 review).
            Entry.filter(pk: id).exclude(extraction_status: "pending")
              .filter { q(extracted_at__isnull: true) | q(extracted_at__lte: now - 24.hours) }
              .update(extraction_status: "pending", extraction_attempts: 0) if wanted
          else
            fresh << Entry.new(**values, feed: feed, guid: row.guid, published_at: row.published_at, last_seen_at: now,
              extraction_status: wanted ? "pending" : "none", extraction_locked_until: Feed::EPOCH)
          end
        end
        # `prepare` fitted every value to its column, so one multi-row insert needs no validation.
        new_ids = Entry.bulk_create(fresh, batch_size: 100).map(&.pk!.as(Int64))
        Queries.fan_out(feed.pk!.as(Int64), new_ids, now)
        guids = parsed.entries.map(&.guid)
        feed.entries.filter(guid__in: guids).update(last_seen_at: now) unless guids.empty?
        # Not `feed.update_columns`: it would set `last_parsed_at` on `feed`, and the worker's SQLITE_BUSY
        # retry with the same `feed` would then skip `first_parse`.
        Feed.filter(pk: feed.pk).update(title: title, site_url: fit(parsed.site_url), language: parsed.language.try(&.[0, 16]),
          last_parsed_at: now, updated_at: now)
        # Names copied from another reader must not freeze the feed's own title (ADR-0027).
        Subscription.filter(feed: feed, title: title).update(title: nil) if first_parse
        Hedgerow::Checkpoint.reach(:ingest_entries_written)
      end
      feed.title = title
      feed.last_parsed_at = now
    end

    # A new subscription gets the feed's 50 newest entries: the newest 10 unread, the rest read.
    def self.backfill(user_id : Int64, feed_id : Int64, now : Time) : Nil
      Queries.copy_entries(user_id, feed_id, read: false, offset: 0, limit: NEW_UNREAD, now: now)
      Queries.copy_entries(user_id, feed_id, read: true, offset: NEW_UNREAD, limit: NEW_READ, now: now)
    end

    private def self.fit(url : String?) : String?
      url if url && url.size <= 2048
    end
  end
end
