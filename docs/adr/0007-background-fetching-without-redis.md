# ADR-0007: Background fetching from a database-backed schedule

Status: Accepted (2026-11-17)

Corrected 2026-11-24 (Phase 1.3 review): one request per host holds within one worker process;
the throughput ceiling is stated below (owner's decisions, 2026-11-23).

## Context
Feeds must be fetched without anyone looking at the page. The owner wants no Redis or Dragonfly if
it can be avoided. The work is one kind of job, "fetch feed X when it is due" (Stage 2 adds "extract
entry Y"), and it is naturally keyed by a database row.

## Decision
No job queue and no extra service. The schedule lives in the `feeds` table.

- `feeds.next_fetch_at` says when a feed is due. `feeds.locked_until` (never null, default 1970) says
  who is working on it.
- **Worker loop** (`Fetching::Worker#run`, every 10 s; at 20 feeds per tick one worker fetches
  about 3,600 feeds per 30 minutes, fewer when hosts are slow; README states this ceiling):
  1. Select up to 20 feeds with `active = true`, at least one subscription, `next_fetch_at <= now`
     and `locked_until <= now`, oldest first.
  2. Hand them to at most `HEDGEROW_FETCH_CONCURRENCY` (default 4) fibers, never two requests to
     one host at the same time. A feed waits unclaimed until a fiber and its host are free.
     This holds within one worker process, across ticks too (a tick waits for its fetches). Two
     worker processes (an external worker plus another, or two web processes during a blue/green
     switch) can each fetch from one host, and a redirect can reach a host another fetch is
     using; README says so. There is no cross-process host lease.
  3. Claim each feed **right before its fetch starts**:
     `Feed.filter(id: id, active: true, next_fetch_at__lte: now, locked_until__lte: now)
     .update(locked_until: now + 5.minutes)`. An affected-row count of 1 means this worker owns the
     feed; 0 means another worker took it, or already fetched it and moved `next_fetch_at` on. The
     claim repeats the due check because the selection in step 1 can be stale. One fetch takes at
     most 30 s (ADR-0009), so 5 minutes covers fetch, parse and store with room to spare.
  4. Fetch, then store the result and the next due time (ADR-0008) and set `locked_until` back to
     1970. No transaction is open during the fetch (ADR-0005).
- A worker that dies leaves a lock that expires after 5 minutes. Nothing else needs recovery.
- **Two ways to run it**, chosen by `HEDGEROW_WORKER`:
  - `inline` (default): the web process starts the loop in a fiber. One container is a complete
    Hedgerow.
  - `external`: the web process does not fetch; `bin/manage worker` runs the loop as its own
    process (its own Meridian role, ADR-0016).
- **Things that do not wait for the loop**: adding a subscription fetches a new feed inside the
  request (10 s limit, ADR-0009) so the user gets an error or entries at once. The fetch happens
  before any row is written; the feed row, its entries and the subscription are then inserted in
  one transaction (ADR-0005), so no worker can see the feed while it is fetched. Two requests for
  the same new URL both fetch; the second insert meets the unique `url_key` (ADR-0027) and uses the
  first row. An existing feed is not fetched again, except an inactive one, which the request
  claims like step 3 without the due and active checks (ADR-0027). OPML import and the "Refresh"
  button only set `next_fetch_at = now` ("Refresh" on an inactive feed also reactivates it,
  ADR-0008).
- **Extraction (Stage 2)** uses the same pattern on `entries`: claim with
  `Entry.filter(id: id, extraction_status: "pending", extraction_locked_until__lte: now)
  .update(extraction_locked_until: now + 2.minutes)`. The worker and the lazy reader frame
  (ADR-0012) both claim this way, so an entry is never extracted twice at once; a frame that loses
  the claim shows the feed content with "Full text is being loaded" and a link to reload the frame.
  A network error, timeout or 5xx adds 1 to `extraction_attempts` and sets
  `extraction_locked_until = now + 30.minutes × attempts`, which doubles as "not before"; the third
  failure sets `failed`. When `Feeds::Ingest` sees an entry's content change and the entry
  qualifies for extraction (ADR-0012), it sets the status back to `pending` with 0 attempts, at
  most once per 24 h per entry (`extracted_at`); the old `extracted_html` is shown until replaced.
- Once a day the loop runs the cleanup from ADR-0025.

## Consequences
- Several workers, or two web containers during a blue/green deploy, are safe: the claim is atomic
  on both databases.
- Crystal runs one thread. With `inline`, parsing a large feed blocks web requests for some tens of
  milliseconds. That is fine for a personal instance; `external` removes it.
- The schedule is visible with plain SQL (`SELECT url, next_fetch_at, failure_count FROM feeds`).
- If Hedgerow ever needs many job kinds, priorities or retries with their own state, this ADR is
  reopened. Mosquito on Redis was rejected now because it adds a service to every install for one
  job kind.
