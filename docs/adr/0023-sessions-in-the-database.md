# ADR-0023: Sessions stored in the database

Status: Accepted (2026-11-17). Server-side sessions decided by the owner on 2026-11-17.

## Context
ADR-0017 needs session rotation, a 30-day lifetime and "changing the password ends every other
session of that user". A cookie session store cannot end a session that lives only in a browser.
`martenframework/marten-db-session` stores sessions in a table, but its rows carry no user id, so
ending one user's sessions would mean decoding every row.

## Decision
- **Own store**: `Accounts::SessionStore`, a Marten session store (subclass of Marten's session
  store base class) registered in the settings as `config.sessions.store`. If Marten's store API
  differs from what this ADR assumes, Marten's docs win and the table below stays.
- **Table `sessions`** (columns in `docs/ARCHITECTURE.md`): `key_digest` (SHA-256 of the cookie
  value, so a database copy does not hand out live sessions), `user_id` (null until sign-in),
  `data` (Marten's serialized session data), `expires_at`, timestamps. A row is written only when
  the session has data; anonymous page views create no row.
- **Cookie**: `hedgerow_session`, 32 random bytes, `HttpOnly`, `SameSite=Lax`, `Path=/`, `Secure`
  unless plain HTTP is allowed (ADR-0024).
- **Rotation**: sign-in replaces the key (new row, old row deleted) and sets `user_id`. Sign-out
  deletes the row and clears the cookie.
- **Lifetime**: 30 days, sliding. A request on a session whose `expires_at` is less than 29 days
  away moves it to now + 30 days, so a session is written at most once a day. An expired row is
  treated as absent.
- **Ending sessions**: changing the password deletes every other row of that user and rotates the
  current one. `bin/manage set_password` and deleting a user (cascade) delete all of them.
- The daily cleanup (ADR-0025) deletes expired rows.

## Consequences
- One indexed read per request on `key_digest`. With SQLite that is microseconds.
- A spec signs in twice in two clients, changes the password in one, and expects the other to be
  signed out; another asserts the cookie value appears nowhere in the table.
- `marten-db-session` is not used.
