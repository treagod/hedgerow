# ADR-0005: SQLite and PostgreSQL, both first class

Status: Accepted (2026-11-17)

Corrected 2026-11-26 (Phase 1.6, owner's decision): the password variable is `HEDGEROW_DATABASE_PASSWORD`
(was `DATABASE_PASSWORD`), prefixed like every other secret (ADR-0016).

Corrected 2026-11-21 (architectural review, at the owner's request): the boot check requires
SQLite 3.37, the minimum Marten 0.7 supports, instead of 3.35.

## Context
A self-hoster should get a working reader from one container and one volume (SQLite). A shared or
larger instance should be able to use PostgreSQL. Both must stay working, so both run in the test
suite.

## Decision
- **One setting**: `DATABASE_URL`. Marten's `db.from_url` picks the backend from the scheme.
  - Default: `sqlite:///app/data/hedgerow.db?journal_mode=wal&busy_timeout=5000&foreign_keys=true`
    (in development `sqlite://./tmp/hedgerow.db?…`).
  - PostgreSQL: `postgres://user@host:5432/hedgerow`. If `HEDGEROW_DATABASE_PASSWORD` is set it becomes the
    password, so the secret can be passed apart from the URL.
- **Portability rules**
  1. Use the Marten ORM. Schema changes are Marten migrations only, with no `execute_sql`.
  2. Raw SQL is allowed only in `src/apps/*/queries.cr`, must be standard SQL that runs unchanged
     on both databases, and has a spec that runs on both.
  3. SQL that cannot be written portably goes in `src/db/dialect.cr`, one method per need with a
     branch per backend. Nothing else may check which backend is in use.
  4. No backend-specific column types: no arrays, no JSON columns, no `citext`, no full-text types.
     Timestamps are UTC. Booleans are booleans.
  5. No `SELECT … FOR UPDATE`. Work is claimed with a conditional `UPDATE` and its affected-row
     count (ADR-0007), which behaves the same on both.
  6. **Unique races** are resolved with `INSERT … ON CONFLICT (<unique columns>) DO NOTHING` in a
     `queries.cr`, followed by a select when the row count is 0. The syntax is the same on both
     (SQLite 3.24 and later; the server checks for at least 3.37, Marten 0.7's minimum, at boot). `DO UPDATE` is not used.
     Code never catches a database error inside a transaction and carries on: on PostgreSQL the
     error has already aborted the transaction.
  7. **No network IO inside a transaction.** Crystal runs one thread; if a fiber waits for the
     network while holding a SQLite write transaction, another fiber's write sleeps in
     `busy_timeout` and blocks that thread, so the first fiber never resumes. Fetch and parse
     first, then open the transaction (`Feeds::Subscribe` fetches before it writes anything).
     Write transactions stay short; bulk deletes run in batches (ADR-0025). A transaction that
     fails with `SQLITE_BUSY` is retried as a whole, at most three times.
  8. **Primary keys on SQLite are `INTEGER PRIMARY KEY AUTOINCREMENT`**, so a deleted row's id is
     never handed out again (ADR-0018; retention deletes rows, ADR-0025). If Marten's migrations do
     not produce that, the phase stops and reports; no `execute_sql`.
- **Tests**: `bin/test-all` runs `crystal spec` once against SQLite and once against PostgreSQL, then
  Playwright (full matrix on SQLite, a functional subset on PostgreSQL, ADR-0020). CI and every
  phase gate use it. The root `compose.yml` provides PostgreSQL 18 on port 5434 for development and
  tests only (ADR-0024).
- SQLite runs in WAL mode with a 5 s busy timeout, so the web process and the worker process can
  share the file on one host. Space is reclaimed as in ADR-0025.

## Consequences
- No database-level full-text search and no updating upsert in the MVP. Search is out of scope
  (ADR-0001).
- SQLite needs web and worker on the same host and volume. It does not work on network file systems.
- A feature that only one backend can do is not built without a new ADR.
