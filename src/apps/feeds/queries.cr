module Feeds
  # Portable raw SQL for the feed tables (ADR-0005): standard SQL that runs unchanged on SQLite and
  # PostgreSQL, `?` placeholders rewritten per backend. Constant booleans are TRUE/FALSE literals.
  module Queries
    # The first statement of a transaction that must not interleave with another one on the same
    # feed or user (ADR-0005): it takes the row's write lock on PostgreSQL and the database's on
    # SQLite. The value does not change. Order: the user's row before any feed's.
    # With *lease*, only while the caller's claim holds (ADR-0007); false when it was lost.
    def self.lock_feed(id : Int64, lease : Time? = nil) : Bool
      return exec("UPDATE feeds SET updated_at = updated_at WHERE id = ?", id) == 1 unless lease
      exec("UPDATE feeds SET updated_at = updated_at WHERE id = ? AND locked_until = ?", id, lease) == 1
    end

    def self.lock_user(id : Int64) : Nil
      exec("UPDATE users SET updated_at = updated_at WHERE id = ?", id)
    end

    # ADR-0005 rule 6: a concurrent insert of the same URL wins, this one writes nothing. Returns
    # whether this call inserted the row; the caller then selects it by `url_key`.
    def self.insert_feed(url : String, url_key : String, title : String, next_fetch_at : Time, now : Time) : Bool
      exec(
        "INSERT INTO feeds (url, url_key, title, active, next_fetch_at, locked_until, failure_count, created_at, updated_at) " \
        "VALUES (?, ?, ?, TRUE, ?, ?, 0, ?, ?) ON CONFLICT (url_key) DO NOTHING",
        url, url_key, title, next_fetch_at, Feed::EPOCH, now, now) == 1
    end

    def self.insert_subscription(user_id : Int64, feed_id : Int64, folder_id : Int64?, title : String?, now : Time) : Bool
      exec(
        "INSERT INTO subscriptions (user_id, feed_id, folder_id, title, created_at, updated_at) " \
        "VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT (user_id, feed_id) DO NOTHING",
        user_id, feed_id, folder_id, title, now, now) == 1
    end

    def self.insert_folder(user_id : Int64, name : String, position : Int32, now : Time) : Bool
      exec(
        "INSERT INTO folders (user_id, name, position, created_at, updated_at) " \
        "VALUES (?, ?, ?, ?, ?) ON CONFLICT (user_id, name) DO NOTHING",
        user_id, name, position, now, now) == 1
    end

    # One unread row per subscriber of *feed_id* for each new entry (ADR-0006). Rows that exist
    # already (a subscription committed meanwhile copied them) are skipped.
    def self.fan_out(feed_id : Int64, entry_ids : Array(Int64), now : Time) : Int64
      return 0_i64 if entry_ids.empty?

      exec(
        "INSERT INTO user_entries (user_id, entry_id, feed_id, published_at, read, starred, created_at, updated_at) " \
        "SELECT s.user_id, e.id, e.feed_id, e.published_at, FALSE, FALSE, ?, ? " \
        "FROM subscriptions s JOIN entries e ON e.feed_id = s.feed_id " \
        "WHERE s.feed_id = ? AND e.id IN (#{(["?"] * entry_ids.size).join(", ")}) " \
        "ON CONFLICT (user_id, entry_id) DO NOTHING",
        [now, now, feed_id] + entry_ids)
    end

    # Copies the feed's entries newest first, from *offset*, at most *limit*, to a new subscriber.
    # Existing rows (starred rows kept from an earlier subscription) keep their state (ADR-0006).
    def self.copy_entries(user_id : Int64, feed_id : Int64, read : Bool, offset : Int32, limit : Int32, now : Time) : Int64
      exec(
        "INSERT INTO user_entries (user_id, entry_id, feed_id, published_at, read, starred, created_at, updated_at) " \
        "SELECT ?, e.id, e.feed_id, e.published_at, #{read ? "TRUE" : "FALSE"}, FALSE, ?, ? FROM entries e " \
        "WHERE e.feed_id = ? ORDER BY e.published_at DESC, e.id DESC LIMIT ? OFFSET ? " \
        "ON CONFLICT (user_id, entry_id) DO NOTHING",
        user_id, now, now, feed_id, limit, offset)
    end

    # The claim of ADR-0007 step 3. It repeats step 1's checks, subscriber included, because the
    # selection can be stale. 1 row means the caller owns the feed until *lease*.
    def self.claim(id : Int64, now : Time, lease : Time) : Bool
      exec("UPDATE feeds SET locked_until = ? WHERE id = ? AND active = TRUE AND next_fetch_at <= ? AND locked_until <= ? " \
           "AND EXISTS (SELECT 1 FROM subscriptions s WHERE s.feed_id = feeds.id)", lease, id, now, now) == 1
    end

    # Feeds the worker may fetch now, oldest first (ADR-0007 step 1).
    def self.due_feeds(now : Time, limit : Int32) : Array({Int64, String})
      query(
        "SELECT f.id, f.url FROM feeds f WHERE f.active = TRUE AND f.next_fetch_at <= ? AND f.locked_until <= ? " \
        "AND EXISTS (SELECT 1 FROM subscriptions s WHERE s.feed_id = f.id) ORDER BY f.next_fetch_at, f.id LIMIT ?",
        [now, now, limit], {Int64, String})
    end

    PENDING_ENTRIES = "SELECT e.id, e.url FROM entries e WHERE e.extraction_status = 'pending' AND e.extraction_locked_until <= ? " \
                      "AND EXISTS (SELECT 1 FROM user_entries ue WHERE ue.entry_id = e.id) " \
                      "ORDER BY e.extraction_locked_until, e.id LIMIT ?"

    # Pending entries the worker may extract now, the longest waiting first (ADR-0007, ADR-0012):
    # only entries someone has a row for, as only feeds someone follows are fetched. The others
    # (the part of a new feed's first document that no subscriber got) wait until someone opens them.
    def self.pending_entries(now : Time, limit : Int32) : Array({Int64, String?})
      query(PENDING_ENTRIES, [now, limit], {Int64, String?})
    end

    UNREAD_COUNTS = "SELECT feed_id, COUNT(*) FROM user_entries WHERE user_id = ? AND read = FALSE GROUP BY feed_id"

    # The user's unread rows per feed, for the sidebar (ARCHITECTURE "Typical queries").
    def self.unread_counts(user_id : Int64) : Hash(Int64, Int64)
      query(UNREAD_COUNTS, [user_id], {Int64, Int64}).to_h
    end

    UNREFERENCED_ENTRY = "NOT EXISTS (SELECT 1 FROM user_entries ue WHERE ue.entry_id = entries.id) " \
                         "AND entries.last_seen_at < (SELECT f.last_parsed_at FROM feeds f WHERE f.id = entries.feed_id)"
    UNUSED_FEED = "NOT EXISTS (SELECT 1 FROM subscriptions s WHERE s.feed_id = feeds.id) " \
                  "AND NOT EXISTS (SELECT 1 FROM user_entries ue WHERE ue.feed_id = feeds.id)"

    # Entries nobody references that were not in their feed's latest parsed document (ADR-0025),
    # from id *after* on.
    def self.unreferenced_entry_ids(after : Int64, limit : Int32) : Array(Int64)
      query("SELECT id FROM entries WHERE id > ? AND #{UNREFERENCED_ENTRY} ORDER BY id LIMIT ?", [after, limit], Int64)
    end

    # Deletes those of *ids* that are still unreferenced.
    def self.delete_unreferenced_entries(ids : Array(Int64)) : Int64
      exec("DELETE FROM entries WHERE id IN (#{(["?"] * ids.size).join(", ")}) AND #{UNREFERENCED_ENTRY}", ids)
    end

    # Feeds without subscriptions and without user_entries rows (ADR-0025), from id *after* on.
    def self.unused_feed_ids(after : Int64, limit : Int32) : Array(Int64)
      query("SELECT id FROM feeds WHERE id > ? AND #{UNUSED_FEED} ORDER BY id LIMIT ?", [after, limit], Int64)
    end

    # Deletes *feed_id* with its entries, in batches, if it is still unused. Returns the entries
    # deleted and whether the feed went.
    def self.delete_unused_feed(feed_id : Int64, batch : Int32) : {Int64, Bool}
      entries = 0_i64
      loop do
        deleted = exec(
          "DELETE FROM entries WHERE id IN (SELECT e.id FROM entries e WHERE e.feed_id = ? ORDER BY e.id LIMIT ?) " \
          "AND EXISTS (SELECT 1 FROM feeds WHERE feeds.id = entries.feed_id AND #{UNUSED_FEED})",
          feed_id, batch)
        entries += deleted
        break if deleted < batch
      end
      {entries, exec("DELETE FROM feeds WHERE id = ? AND #{UNUSED_FEED}", feed_id) == 1}
    end

    private def self.exec(sql : String, *args) : Int64
      exec(sql, args.to_a)
    end

    private def self.exec(sql : String, args : Array) : Int64
      conn = Marten::DB::Connection.default
      conn.open { |db| db.exec(placeholders(conn, sql), args: args.map(&.as(::DB::Any))).rows_affected }
    end

    private def self.query(sql : String, args : Array, as types)
      conn = Marten::DB::Connection.default
      conn.open { |db| db.query_all(placeholders(conn, sql), args: args.map(&.as(::DB::Any)), as: types) }
    end

    private def self.placeholders(conn : Marten::DB::Connection::Base, sql : String) : String
      number = 0
      sql.gsub("?") { conn.parameter_id_for_ordered_argument(number += 1) }
    end
  end
end
