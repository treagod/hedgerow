# ADR-0005: SQLite and PostgreSQL, both first class

Status: Proposed (2026-11-12)

## Context
A self-hoster should get a working reader from one container and one volume (SQLite). A shared or
larger instance should be able to use PostgreSQL. Both must stay working, so both run in the test
suite.

## Decision
- **One setting**: `DATABASE_URL`. Marten's `db.from_url` picks the backend from the scheme.
  - Default: `sqlite:///app/data/hedgerow.db?journal_mode=wal&busy_timeout=5000&foreign_keys=true`
    (in development `sqlite://./tmp/hedgerow.db?…`).
  - PostgreSQL: `postgres://user@host:5432/hedgerow`. If `DATABASE_PASSWORD` is set it becomes the
    password, so the secret can be passed apart from the URL.
- **Portability rules**
  1. Use the Marten ORM. Schema changes are Marten migrations only, with no `execute_sql`.
  2. Raw SQL is allowed only in `src/apps/*/queries.cr`, must be standard SQL that runs unchanged
     on both databases, and has a spec that runs on both.
  3. SQL that cannot be written portably goes in `src/db/dialect.cr`, one method per need with a
     branch per backend. The file starts empty. Nothing else may check which backend is in use.
  4. No backend-specific column types: no arrays, no JSON columns, no `citext`, no full-text types.
     Timestamps are UTC. Booleans are booleans.
  5. No `SELECT … FOR UPDATE`. Work is claimed with a conditional `UPDATE` and its affected-row
     count (ADR-0007), which behaves the same on both.
- **Tests**: `bin/test-all` runs `crystal spec` once against SQLite and once against PostgreSQL, then
  Playwright against both (ADR-0020). CI and every phase gate use it. `compose.yml` provides
  PostgreSQL 18 on port 5434 for development and tests.
- SQLite runs in WAL mode with a 5 s busy timeout, so the web process and the worker process can
  share the file on one host.

## Consequences
- No database-level full-text search and no upsert syntax in the MVP. Search is out of scope
  (ADR-0001); upserts are "select, then insert, retry on unique violation" inside a transaction.
- SQLite needs web and worker on the same host and volume. It does not work on network file systems.
- A feature that only one backend can do is not built without a new ADR.
