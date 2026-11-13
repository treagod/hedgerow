# ADR-0017: CSRF, sign-in rate limits, security headers, sessions

Status: Proposed (2026-11-12)

## Decision
**CSRF**
- Marten's CSRF protection stays on for every unsafe method. Every form renders `{% csrf_token %}`.
- The layout renders `<meta name="csrf-token">`. Turbo sends it on its own requests; the few
  `fetch` calls in Stimulus controllers (Stage 3: reading position, offline replay) send it as
  `X-CSRFToken` and use `fetch(…, {keepalive: true})`, never `navigator.sendBeacon` (it cannot set
  headers).
- No handler disables CSRF. A spec posts to every unsafe route without a token and expects 403.

**Client address and rate limits**
- `Accounts::ClientIP`: trust
  `X-Forwarded-For` only when the socket peer is loopback or private, and take its right-most
  entry that is not itself a proxy. `request.client_ip_address` uses it. Nothing uses the raw
  socket peer for a decision.
- `marten_throttle` with `identifier: ->(r) { r.client_ip_address || "unknown" }` and these rules:

| Route | Method | Limit |
| --- | --- | --- |
| `/sign-in` | POST | 5 per minute per client address, plus 10 per 15 minutes per submitted e-mail (second rule keyed on the lower-cased e-mail) |
| `/sign-up` | POST | 5 per 10 minutes |
| `/settings/password` | POST | 5 per 15 minutes |
| `/feeds/new`, `/opml/import` | POST | 30 per 10 minutes (each can cause outbound requests) |
| `/img/*` | GET | 600 per minute |

- Counters live in `Marten.cache`, an in-memory store. With one web process that is exact; during
  a blue/green switch two processes count separately for a few seconds. Several web hosts would
  need a shared cache; that is out of scope.
- A failed sign-in answers the same message and takes the same time whether or not the e-mail
  exists (compare against a dummy hash when there is no user).

**Sessions**: cookie `HttpOnly`, `SameSite=Lax`, `Secure` in production; the session id is
rotated at sign-in and cleared at sign-out; 30-day lifetime. Changing the password ends every other
session of that user.

**Headers** (production; one middleware, `Hedgerow::SecurityHeaders`)
- `Content-Security-Policy: default-src 'self'; script-src 'self' 'nonce-<n>'; style-src 'self';
  img-src 'self' data:; font-src 'self'; connect-src 'self'; manifest-src 'self'; worker-src 'self';
  frame-src 'none'; frame-ancestors 'none'; object-src 'none'; base-uri 'none'; form-action 'self'`.
  The nonce is `request.content_security_policy_nonce` and goes only on the importmap script.
  With `ASSETS_URL` set, its origin is added to `script-src`, `style-src`, `font-src` and `img-src`.
- No `style="…"` attributes in templates, so `style-src` needs no `'unsafe-inline'`. Values a
  template would put in a style attribute become classes or `<progress>` elements.
- `X-Content-Type-Options: nosniff`, `Referrer-Policy: same-origin`, `X-Frame-Options: DENY`,
  `Cross-Origin-Opener-Policy: same-origin`, `Permissions-Policy: camera=(), microphone=(),
  geolocation=()`. HSTS is left to the TLS-terminating proxy and documented in the README.

**Uploads and bodies**: `request_max_body_size` 2 MB (OPML is the only upload). OPML is parsed with
`XML` options `NONET`, no entity substitution, at most 2,000 outlines and 3 levels of nesting.

**Logging**: request logs contain method, path, status and duration, never bodies, cookies,
`Authorization` headers or query strings of `/sign-up` (invitation tokens).

## Consequences
- A spec suite in `spec/security/` covers each paragraph: CSRF, both throttle keys, the
  forwarded-for rules, session rotation, the exact CSP string, absence of `style=` and inline
  `<script>` in rendered pages, OPML limits.
