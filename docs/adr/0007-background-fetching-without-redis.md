# ADR-0007: Background fetching from a database-backed schedule

Status: Proposed (2026-11-12)

## Context
Feeds must be fetched without anyone looking at the page. The owner wants no Redis or Dragonfly if
it can be avoided. The work is one kind of job, "fetch feed X when it is due" (Stage 2 adds "extract
entry Y"), and it is naturally keyed by a database row.

## Decision
No job queue and no extra service. The schedule lives in the `feeds` table.

- `feeds.next_fetch_at` says when a feed is due. `feeds.locked_until` (never null, default 1970) says
  who is working on it.
- **Worker loop** (`Fetching::Worker#run`, every 10 s):
  1. Select up to 20 feeds with `active = true`, at least one subscription, and
     `next_fetch_at <= now`, oldest first.
  2. Claim each: `Feed.filter(id: id, locked_until__lte: now).update(locked_until: now + 5.minutes)`.
     An affected-row count of 1 means this worker owns the feed; 0 means another worker took it.
  3. Fetch claimed feeds with at most `HEDGEROW_FETCH_CONCURRENCY` (default 4) fibers, never two
     requests to one host at the same time.
  4. Store the result and the next due time (ADR-0008) and set `locked_until` back to 1970.
- A worker that dies leaves a lock that expires after 5 minutes. Nothing else needs recovery.
- **Two ways to run it**, chosen by `HEDGEROW_WORKER`:
  - `inline` (default): the web process starts the loop in a fiber. One container is a complete
    Hedgerow.
  - `external`: the web process does not fetch; `bin/manage worker` runs the loop as its own
    process (its own Meridian role, ADR-0016).
- **Things that do not wait for the loop**: adding a subscription fetches the feed inside the
  request (10 s limit) so the user gets an error or entries at once. OPML import and the "Refresh"
  button only set `next_fetch_at = now`.
- Once a day the loop runs the cleanup from ADR-0006.

## Consequences
- Several workers, or two web containers during a blue/green deploy, are safe: the claim is atomic
  on both databases.
- Crystal runs one thread. With `inline`, parsing a large feed blocks web requests for some tens of
  milliseconds. That is fine for a personal instance; `external` removes it.
- The schedule is visible with plain SQL (`SELECT url, next_fetch_at, failure_count FROM feeds`).
- If Hedgerow ever needs many job kinds, priorities or retries with their own state, this ADR is
  reopened. Mosquito on Redis was rejected now because it adds a service to every install for one
  job kind.
