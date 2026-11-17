# ADR-0026: A time zone per user

Status: Accepted (2026-11-17)

## Context
"Today" and every date in the UI depend on where the reader is. Storing no time zone made "Today"
mean "the last 24 hours" and printed dates in UTC.

## Decision
- `users.time_zone` holds an IANA name (`Europe/Berlin`), validated with `Time::Location.load`. A
  new account gets `HEDGEROW_DEFAULT_TIME_ZONE` (default `UTC`); the user changes it with a select
  under `/settings`, listed from the system's tz database (the image ships `tzdata`, ADR-0016).
- The database stays in UTC (ADR-0005). Conversion happens only when a query needs a local
  boundary or a template prints a time.
- **Today** is `published_at >= <start of the current day in the user's zone, as UTC>`.
- Absolute dates in the reader and on cards use the user's zone and locale through the one date
  helper (ADR-0014). Relative times ("3 h ago") are zone-independent.
- No JavaScript detects the zone; a browser's zone and the account's zone may differ, and the
  account wins on every device.

## Consequences
- One more select on `/settings`. Users outside the default zone must set it once; the settings
  page shows the current zone next to the local time it produces.
- Specs: "Today" for a user in `Pacific/Auckland` and one in `America/Los_Angeles` at the same
  instant returns different rows; an unknown zone name is rejected.
