module Maintenance
  # The daily cleanup of ADR-0025, run by the worker loop. Every step is idempotent and deletes in
  # batches of 1,000 rows, each its own statement, so two workers during a deploy do no harm.
  module Cleanup
    Log   = ::Log.for("hedgerow.cleanup")
    BATCH = 1000

    def self.run(now : Time = Time.utc, settings : Hedgerow::Settings = Hedgerow.settings) : Hash(String, Int64)
      counts = Hash(String, Int64).new(0_i64)
      read_before = now - settings.keep_read_days.days
      unread_before = now - settings.keep_unread_days.days
      # Per user, so each delete uses the (user_id, updated_at) index; starred rows are never deleted.
      Accounts::User.all.order(:id).pluck(:id).each do |(user_id)|
        rows = Feeds::UserEntry.filter(user_id: user_id, starred: false)
        counts["read"] += delete(rows.filter(read: true, updated_at__lt: read_before))
        counts["unread"] += delete(rows.filter(read: false, updated_at__lt: unread_before))
      end
      # Both walks move on by id, so a batch in which nothing qualifies any more does not end them.
      after = 0_i64
      until (ids = Feeds::Queries.unreferenced_entry_ids(after, BATCH)).empty?
        Hedgerow::Checkpoint.reach(:cleanup_entries_selected)
        counts["entries"] += Feeds::Queries.delete_unreferenced_entries(ids)
        after = ids.last
      end
      after = 0_i64
      until (ids = Feeds::Queries.unused_feed_ids(after, BATCH)).empty?
        ids.each do |feed_id|
          entries, gone = Feeds::Queries.delete_unused_feed(feed_id, BATCH)
          counts["entries"] += entries
          counts["feeds"] += 1 if gone
        end
        after = ids.last
      end
      counts["sessions"] = delete(Accounts::Session.filter(expires_at__lte: now))
      counts["invitations"] = delete(Accounts::Invitation.filter(expires_at__lte: now))
      Hedgerow::DB::Dialect.incremental_vacuum
      Log.info { "Cleanup: " + %w(read unread entries feeds sessions invitations).join(", ") { |k| "#{counts[k]} #{k}" } }
      counts
    end

    private def self.delete(rows : Marten::DB::Query::Set(M)) : Int64 forall M
      total = 0_i64
      loop do
        ids = rows.order(:id).limit(BATCH).pluck(:id).map(&.[0])
        break if ids.empty?
        Hedgerow::Checkpoint.reach(:cleanup_selected)
        # The filters again: a row starred or a session renewed since the select stays.
        deleted = rows.filter(pk__in: ids).delete(raw: true)
        Log.debug { "#{M.db_table}: #{deleted}" }
        total += deleted
      end
      total
    end
  end
end
