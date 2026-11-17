# ADR-0025: Retention, storage limits and the daily cleanup

Status: Accepted (2026-11-17). Retention periods and limits decided by the owner on 2026-11-17.

## Context
ADR-0006 stores one row per user and entry and, so far, never deletes anything but unused feeds.
Without limits a feed with a long archive, or years of reading, grows the database without bound.
SQLite does not give freed pages back to the file system on its own.

## Decision
**What is kept**
- `user_entries` rows: **read** rows unchanged for `HEDGEROW_KEEP_READ_DAYS` (default 60) days and
  **unread** rows unchanged for `HEDGEROW_KEEP_UNREAD_DAYS` (default 180) days are deleted.
  "Unchanged" is measured on `updated_at`, which every state change touches (ADR-0018), so marking
  something unread or unstarring it starts the clock again. **Starred** rows are never deleted.
- **Shared entries** are deleted when no `user_entries` row references them **and** they were not
  in the feed's latest parsed document (`entries.last_seen_at < feeds.last_parsed_at`). An item
  still in the feed is kept, otherwise the next fetch would insert it again as new and unread.
- **Feeds** with no subscriptions and no `user_entries` rows are deleted with their entries.

**Limits at the door**
- One fetch stores at most the **200 newest items** of the document (by date, document order for
  ties and undated items). The rest are ignored.
- A **new subscription** copies only the feed's **50 newest** entries: the newest 10 unread, the
  other 40 read (ADR-0006).
- After a parsed 200 response, `Feeds::Ingest` sets `last_seen_at = now` on the entries in the
  document with one `UPDATE … WHERE feed_id = ? AND guid IN (…)`, and `feeds.last_parsed_at`.

**The daily cleanup** (`Maintenance::Cleanup`, run by the worker loop, ADR-0007)
- Each worker process runs it 10 minutes after start and then every 24 hours. Every step is
  idempotent, so two processes during a deploy do no harm.
- Order: expired `user_entries` (per user, using the `(user_id, updated_at)` index), unreferenced
  entries, unused feeds, expired sessions (ADR-0023) and invitations, then SQLite space.
- Deletes run in batches of 1,000 rows, each batch its own short transaction (ADR-0005).
- **SQLite space**: a new database is created with `PRAGMA auto_vacuum = INCREMENTAL`, set by
  `src/db/dialect.cr` before the first migration. After each cleanup the worker runs
  `PRAGMA incremental_vacuum`. `bin/manage vacuum` runs a full `VACUUM` (needs free disk space of
  the database's size and blocks writes while it runs); it also converts a database created
  without incremental mode. PostgreSQL's autovacuum needs nothing from Hedgerow.
- The cleanup logs one line with the counts per step.

## Consequences
- A reader who never opens Hedgerow for six months finds unread items from the last 180 days and
  every star.
- A sync API (ADR-0018) must report deletions or tolerate items that disappear.
- Storage is bounded by roughly (60 to 180 days of items per subscription) plus 200 items per feed
  plus every starred item.
- Specs: each retention rule with timestamps moved back; an unreferenced entry still in the feed is
  kept and the next fetch inserts nothing; one that left the feed is deleted; the 201st item of a
  document is not stored; a new subscription gets 50 rows.
