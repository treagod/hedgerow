# ADR-0028: "Mark all read" covers what had arrived when the page was rendered

Status: Accepted (2026-11-17)

## Context
Lists are ordered by `published_at` (ADR-0003). Feeds deliver items late, sometimes with a date
days in the past, so a new item can sort into the middle of a list the user has already looked at.
"Mark all read" must not swallow items that arrived after the page was rendered.

## Decision
- Every list page renders `up_to` = the largest `user_entries.id` in the scope at render time.
  `user_entries` ids grow with insertion and are never reused (ADR-0005, ADR-0018), so they are an
  ingest-order cursor, independent of `published_at`.
- `POST <scope>/mark-read` with `up_to` runs one
  `UPDATE user_entries SET read = true, updated_at = now WHERE user_id = ? AND read = false AND
  id <= ? AND <scope>` through `UserEntry.mark_all_read!` (ADR-0006).
- Rows inserted later, by ingest or by a new subscription, have larger ids and stay unread, whatever
  their date. A missing or non-numeric `up_to` answers 400.
- The scope covers all of it, not only the entries loaded on screen.

## Consequences
- On PostgreSQL, an ingest transaction still open while the page rendered can commit a smaller id
  afterwards, which the next "mark all read" covers. The window is one ingest transaction; accepted.
- Spec: render, ingest an item dated a week ago, mark all read: the new item stays unread.
