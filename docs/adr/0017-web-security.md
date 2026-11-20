# ADR-0017: CSRF, sign-in rate limits, security headers, sessions

Status: Accepted (2026-11-17)

Corrected 2026-11-20 (Phase 1.1 review): the CSRF header is `X-CSRF-Token`, the name Marten reads
and Turbo sends, not `X-CSRFToken`. The rate limits are approximate, see the note below the table.

## Decision
**CSRF**
- Marten's CSRF protection stays on for every unsafe method. Every form renders `{% csrf_token %}`.
- The layout renders `<meta name="csrf-token">`. Turbo sends it on its own requests; the few
  `fetch` calls in Stimulus controllers (Stage 3: reading position, offline replay) send it as
  `X-CSRF-Token` and use `fetch(…, {keepalive: true})`, never `navigator.sendBeacon` (it cannot set
  headers).
- No handler disables CSRF. A spec posts to every unsafe route without a token and expects 403.

**Client address and rate limits**
- `HEDGEROW_TRUSTED_PROXIES` lists the IPs and CIDRs of proxies in front of Hedgerow. Default
  empty; `deploy/compose.yml` and the Meridian examples preset it (ADR-0024).
- `Accounts::ClientIP.resolve(peer, forwarded_for, trusted)`:
  1. If the socket peer is not in the trusted list, the client is the peer and `X-Forwarded-For`
     is ignored.
  2. Otherwise walk the `X-Forwarded-For` entries from right to left, skipping entries that are
     in the trusted list. The first entry that is not is the client.
  3. An unparsable entry ends the walk, and so does running out of entries (every entry is
     trusted); the client is then the socket peer.
  A peer being loopback or private never makes it trusted, and the first (leftmost) entry is never
  taken as a fallback. `request.client_ip_address` uses this. Nothing uses the raw socket peer
  for a decision.
- The same trust decides `X-Forwarded-Proto` (ADR-0024). From any other peer, both headers are
  removed before Marten reads them. The first request carrying `X-Forwarded-For` from an untrusted
  peer logs one warning naming `HEDGEROW_TRUSTED_PROXIES`.
- `marten_throttle` rules. Signed-out routes count per client address
  (`r.client_ip_address || "unknown"`); signed-in routes count per user id **and** per client
  address, and either limit applies:

| Route | Method | Limit |
| --- | --- | --- |
| `/sign-in` | POST | 5 per minute per client address, plus 10 per 15 minutes per submitted e-mail (second rule keyed on the lower-cased e-mail) |
| `/sign-up` | POST | 5 per 10 minutes |
| `/settings/password`, `/settings/delete-account` | POST | 5 per 15 minutes |
| `/feeds/new`, `/opml/import` | POST | 30 per 10 minutes (each can cause outbound requests) |
| `/entries/<id>/full-text` | POST | 30 per 10 minutes (each can cause an outbound request) |
| `/img/*` | GET | 600 per minute |

- The windows are approximate: `marten_throttle` weights the previous bucket to estimate a rolling
  window instead of keeping exact timestamps. That is enough against guessing and flooding; a
  spec checks the status at each threshold, not the exact second a limit resets.

- Counters live in `Marten.cache`, an in-memory store. With one web process that is exact; during
  a blue/green switch two processes count separately for a few seconds. Several web hosts would
  need a shared cache; that is out of scope.
- A failed sign-in answers the same message and takes the same time whether or not the e-mail
  exists (compare against a dummy hash when there is no user).

**Sessions** are stored in the database (ADR-0023): cookie `HttpOnly`, `SameSite=Lax`, `Secure`
unless plain HTTP is allowed (ADR-0024); the session key is rotated at sign-in and deleted at
sign-out; 30-day sliding lifetime. Changing the password ends every other session of that user.

**Headers** (production; one middleware, `Hedgerow::SecurityHeaders`)
- `Content-Security-Policy: default-src 'self'; script-src 'self' 'nonce-<n>'; style-src 'self'
  'nonce-<n>'; img-src 'self' data:; font-src 'self'; connect-src 'self'; manifest-src 'self';
  worker-src 'self'; frame-src 'none'; frame-ancestors 'none'; object-src 'none'; base-uri 'none';
  form-action 'self'`.
  The nonce is `request.content_security_policy_nonce`. It goes on the importmap script and into
  `<meta name="csp-nonce" content="<n>">`, from which Turbo takes it for the `<style>` element of
  its progress bar. With `ASSETS_URL` set, its origin is added to `script-src`, `style-src`,
  `font-src` and `img-src`.
- No `style="…"` attributes in templates; a nonce does not allow them, and `style-src` has no
  `'unsafe-inline'`. Values a template would put in a style attribute become classes or
  `<progress>` elements.
- `X-Content-Type-Options: nosniff`, `Referrer-Policy: same-origin`, `X-Frame-Options: DENY`,
  `Cross-Origin-Opener-Policy: same-origin`, `Permissions-Policy: camera=(), microphone=(),
  geolocation=()`. HSTS is sent by the app on HTTPS responses (ADR-0024).

**Uploads and bodies**: `request_max_body_size` 2 MB (OPML is the only upload). OPML is parsed with
`XML` options `NONET`, no entity substitution, at most 2,000 outlines and 3 levels of nesting; the
per-user subscription limit applies on top (ADR-0027).

**Logging**: request logs contain method, path, status and duration, never bodies, cookies,
`Authorization` headers or query strings of `/sign-up` (invitation tokens).

## Consequences
- A spec suite in `spec/security/` covers each paragraph: CSRF, every throttle key (per address
  and per user), the forwarded-for rules (direct client, one and two trusted proxies, a spoofed
  header, an untrusted private peer, garbage, every entry trusted, empty trusted list), session rotation, the exact CSP
  string with the nonce in both places, absence of `style=` and inline `<script>` in rendered
  pages, OPML limits.
