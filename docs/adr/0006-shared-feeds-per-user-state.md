# ADR-0006: Shared feeds and entries, one state row per user and entry

Status: Proposed (2026-11-12)

## Context
Two users subscribing to the same feed must cause one fetch, not two. Each user still has their own
folders, titles, read state and stars. Lists and unread counters must be simple queries on both
databases (ADR-0005) and simple enough for a later sync API (ADR-0018).

## Decision
The full schema is in `docs/ARCHITECTURE.md` (section "Data model"). The shape:

- **Shared**: `feeds` (one row per feed URL, unique) and `entries` (one row per item, unique on
  `feed_id` + `guid`).
- **Per user**: `folders`, `subscriptions` (user + feed, optional folder, optional custom title) and
  `user_entries`.
- **`user_entries` is written at ingest (fan-out on write)**: when the fetcher stores a new entry it
  inserts one row per subscription of that feed, `read = false`. The row carries `user_id`,
  `entry_id`, `feed_id`, `read`, `starred` and a copy of the entry's `published_at`.
- Every list and counter reads `user_entries` filtered by `user_id`:
  unread = `read = false`, starred = `starred = true`, a feed = `feed_id`, a folder = the
  `feed_id`s of its subscriptions. Sidebar counters are one grouped count.
- **Subscribing** inserts rows for every existing entry of the feed: the newest 10 unread, the rest
  read. **Unsubscribing** deletes the user's rows for that feed except starred ones, which stay
  visible under Starred.
- **Mark all read** is one `UPDATE … SET read = true` on the scope's rows.
- **Entry identity**: `guid` is the feed's `<guid>` / Atom `<id>` / JSON Feed `id`; if missing, the
  entry URL; if that is missing too, the SHA-256 of title and published date. An entry seen again
  with a changed content hash is updated in place; user state is untouched.
- `published_at` is the feed's date, or the time of first sight when the feed has none or claims a
  future date.
- **Cleanup**: a feed with no subscriptions and no `user_entries` rows is deleted with its entries
  by the worker's daily cleanup. There is no age-based pruning in the MVP.

## Consequences
- Storage grows with entries × subscribers. For a self-hosted instance with a handful of users that
  is small; it is the price for trivial queries.
- The denormalised `feed_id` and `published_at` in `user_entries` must be written by one code path
  only (`Feeds::Ingest`), and a spec asserts they match the entry.
- Rejected: computing read state from "everything before timestamp X is read" plus exception rows.
  It saves rows but needs outer joins with per-user conditions in every list and counter.
