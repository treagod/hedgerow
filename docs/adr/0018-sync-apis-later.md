# ADR-0018: No Google Reader or Fever API yet; keep the data model ready for one

Status: Proposed (2026-11-12)

## Context
Native clients (Reeder, NetNewsWire, ReadKit, FeedMe, …) talk to self-hosted readers through the
Google Reader API (as FreshRSS and Miniflux implement it) or the Fever API. The MVP is the web app
and PWA only (ADR-0001). Adding an API later must not need a schema rewrite.

## Decision
Build neither API now. Keep these properties, which both APIs need, from Stage 1 on:

| Need | How the Stage 1 schema provides it |
| --- | --- |
| Stable numeric ids for items, feeds and folders | Integer primary keys on `entries`, `feeds`, `folders`, `subscriptions`; never reused, never renumbered |
| Read and starred per user and item | `user_entries.read`, `user_entries.starred` (ADR-0006) |
| "What changed since X" for incremental sync | `user_entries.updated_at` with an index on `(user_id, updated_at)`; every state change goes through one model method that touches it |
| Item lists by time | `user_entries.published_at` (copied) and `entries.created_at` |
| Labels/groups | `folders` are flat, one level, one folder per subscription: maps to Google Reader labels and Fever groups without loss |
| Unread counts per feed and folder | The same grouped count the sidebar uses |
| Separate credentials for API clients | Not now. A later `api_tokens` table (user, hashed token, created, last used) so API clients never see the login password; Fever's MD5 scheme would use a token, not the password |

## Consequences
- The API, when it comes, is a new app (`src/apps/sync_api/`) with its own ADR choosing Google
  Reader, Fever or both. It reads and writes the existing tables through the same model methods
  as the web UI.
- Anything in Stages 1 to 4 that would break one of the rows above needs this ADR updated first.
