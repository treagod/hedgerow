# Hedgerow build plan

Decisions are in [`docs/adr/`](adr/), the shape of the system and the data model in
[`docs/ARCHITECTURE.md`](ARCHITECTURE.md). This file says what to build, in which order, and how
each step is proven.

| Stage | Phases | Result |
| --- | --- | --- |
| 1. RSS basics and the app shell | 1.0–1.6 | Multi-user reader: accounts, feeds, folders, OPML, background fetching, the full three-column shell in both themes, deployable image |
| 2. Full-text reader | 2.1–2.2 | Feed content first, our own Readability port otherwise; paywalls respected |
| 3. Mobile PWA | 3.1–3.4 | Installable, offline reading, reading position across devices, touch navigation, documented iOS limits |
| 4. Bring your own AI (after the MVP) | 4.1–4.4 | Per-user provider keys; summary, translation, questions, smart filters (ADR-0022) |

Stages 1 to 3 are the MVP (ADR-0001). Stage 4 starts only when the owner says so.

## How to work through this plan

- **One phase per agent session.** Read `AGENTS.md`, `docs/ARCHITECTURE.md`, every ADR the phase
  lists and the phase's section here before writing code.
- Work only on the phase's checklist. Do not build anything a later phase lists, even if it looks
  like one line. Tick a box only when the code and the spec that proves it exist and pass.
- **The gate is a command.** A phase is done when its gate command passes. Then write under the
  gate: `Gate passed (YYYY-MM-DD): bin/test-all — SQLite N examples, PostgreSQL N examples,
  Playwright N passed, 0 failed`, plus anything a later phase must know.
- If an ADR turns out to be wrong, or a gate cannot pass without breaking an ADR, **stop and
  report**. Do not work around it and do not edit an accepted ADR on your own.
- Do not commit, push or deploy unless the owner asks for it in that session.

### Done means, for every phase
1. `bin/test-all` passes (both databases, Playwright on both).
2. Every new user-visible string exists in `src/locales/en.yml` and `de.yml` (ADR-0014).
3. Every new unsafe route is in the list in `spec/security/csrf_spec.cr` (ADR-0017).
4. Every new page is in the page walk of `e2e/pages.spec.ts` (axe in both themes, screenshots).
5. Every new environment variable is in the table in ADR-0016 and in `README.md`.
6. No inline `<script>`, `style="…"` or `on…=` attribute; `spec/security/templates_spec.cr` checks it.
7. The phase's boxes are ticked and the gate record is written.

### Test commands
| Command | What it runs |
| --- | --- |
| `bin/test-all` | `crystal spec` on SQLite, `crystal spec` on PostgreSQL (port 5434 from `compose.yml`), then Playwright against a server on each. Stops at the first failure and names the backend. Screenshots only on the SQLite run. |
| `crystal spec` | One backend, from `DATABASE_URL` (default SQLite `./tmp/test.db`). Fine while iterating; never a gate. |
| `npx playwright test [file]` | Playwright only; `E2E_DATABASE_URL` selects the backend. |
| `bin/smoke-container` | Builds the image and checks it from the outside (Phase 1.0, extended in 1.6). |

### Test infrastructure (built in Phase 1.0, used by every phase)
- **Fixture server**: `spec/support/fixture_server.cr`, an `HTTP::Server` on `127.0.0.1` that serves
  `spec/fixtures/` plus dynamic routes added as phases need them (`/status/<code>`,
  `/redirect/<code>?to=<url>`, `/etag/<file>`, `/slow?ms=`, `/big?bytes=`, `/retry-after?seconds=`).
  It counts requests per path and records overlapping requests, so specs can assert "fetched once"
  and "never two at a time". `bin/fixture-server` runs it standalone on port 4599 for Playwright.
- **Loopback exception for tests**: `Fetching::SafeHTTP.allow_loopback_for_specs!(port)` allows
  exactly `127.0.0.1:<port>`; every other loopback or private address stays blocked. It raises
  unless `Marten.env.test?`. Crystal specs call it with the fixture server's port. The Playwright
  server is started by `bin/e2e-server` with `MARTEN_ENV=test HEDGEROW_E2E=1`, which makes
  `src/server.cr` call it for port 4599 at boot.
- **Resolver hook**: `Fetching::SafeHTTP.resolver` (a proc from host name to addresses) is
  replaceable in specs, so "a name that resolves to 10.0.0.5" needs no real DNS.
- **Playwright** (ADR-0020): projects `desktop` 1440×900, `tablet` 1024×768, `phone` 390×844
  (touch), each as `-light` and `-dark`, plus `desktop-system-dark` (theme `system`,
  `colorScheme: "dark"`), `no-js-desktop` and `no-js-phone`. `bin/e2e-server` resets the e2e
  database, migrates and starts the server on port 8100. `e2e/global-setup.ts` signs up the admin
  and the users `light@example.test`, `dark@example.test` and `system@example.test` (theme set
  through `/settings`) and stores one `storageState` per user. Helpers in `e2e/support/`:
  `checkA11y(page)` (axe, `wcag2aa`, fails on any violation), `shot(page, name)` (writes
  `tmp/screenshots/<project>/<name>.png` when `E2E_SCREENSHOTS=1`), `addFixtureFeed(page, path)`.

---

## Stage 1: RSS basics and the full app shell

### Phase 1.0: Skeleton

Read first: ADR-0002, 0005, 0013, 0014, 0015, 0016, 0019, 0020.

Gate: `bin/test-all` and `bin/smoke-container` pass.
- `spec/hedgerow/health_spec.cr`: `GET /health` answers 200 `ok` after a `SELECT 1`, 503 when the
  database is unreachable.
- `spec/hedgerow/settings_spec.cr`: `DATABASE_URL` with and without `DATABASE_PASSWORD`; SQLite
  options from the query string; production boot without `HEDGEROW_SECRET_KEY` or
  `HEDGEROW_ALLOWED_HOSTS` raises with a message naming the variable.
- `spec/hedgerow/i18n_spec.cr`: `en.yml` and `de.yml` have the same keys; no template in
  `src/apps/*/templates` or `src/templates` has literal text outside `{% translate %}` (regex).
- `spec/apps/lucide/`: the copied specs pass.
- `e2e/smoke.spec.ts`: `/sign-in` renders the auth layout (leaf mark, wordmark, heading) in every
  project; in `-dark` projects (via `colorScheme`, no user yet) the body background is the dark
  canvas token; every request goes to the app's own origin; fonts load (`document.fonts.check`);
  axe passes; screenshot `sign-in`.
- `bin/smoke-container`: builds the image with Podman, runs it with a fresh volume and
  `--read-only --tmpfs /tmp`, waits for `/health` to say `ok`, asserts the process user is not
  root (`podman exec … id -u`), stops and removes it.

- [ ] Project from `marten new project hedgerow`, reshaped to the layout in `docs/ARCHITECTURE.md`;
      `shard.yml` with the pins from ADR-0002 (record the exact Marten commit in `shard.yml`),
      `shard.lock` kept
- [ ] `config/settings/{base,development,test,production}.cr` read the variables from ADR-0016;
      `DATABASE_URL` via `db.from_url`, `DATABASE_PASSWORD` merged in; empty `src/db/dialect.cr`
      with a comment pointing to ADR-0005
- [ ] `compose.yml`: PostgreSQL 18 on port 5434 with databases `hedgerow`, `hedgerow_test`,
      `hedgerow_e2e`
- [ ] `/health` handler and route
- [ ] Assets: design system CSS copied to `src/assets/css/` with cascade layers and the `app-` prefix
      (ADR-0002), empty `reader.css`; illustrations copied; fonts in `src/assets/fonts/` with
      `OFL.txt` each and a `README.md` naming source, version and the `pyftsubset` command used
      (ADR-0015); `@font-face` in `tokens.css`
- [ ] Importmap with vendored Turbo 8 and Stimulus 3 (exact versions in
      `src/assets/js/vendor/README.md`); `theme-boot.js`; Stimulus `theme` controller (ADR-0013)
- [ ] Lucide icons via the `marten-lucide` shard (`treagod/marten-lucide`, ADR-0015): dependency in
      `shard.yml`, app registered and icon version pinned in `config/settings/base.cr` (1.37.0)
- [ ] `src/locales/en.yml`, `de.yml`; `layouts/base.html` (html, head, `data-theme`, nonce on the
      importmap) and `layouts/auth.html`; a `/sign-in` page that renders the auth layout (the form
      comes in 1.1)
- [ ] `bin/setup` (shards, `lucide sync`, `tmp/`, migrate), `bin/dev`, `bin/test-all`,
      `bin/e2e-server`, `bin/fixture-server`, `bin/smoke-container`
- [ ] Fixture server and `SafeHTTP.allow_loopback_for_specs!` stub (the guard itself is 1.2)
- [ ] Playwright: `package.json` (pinned `@playwright/test`, `@axe-core/playwright`),
      `playwright.config.ts` with the projects above, `e2e/support/`, `e2e/global-setup.ts`
      (sign-ups are added in 1.1)
- [ ] `Containerfile` (ADR-0016): build stage `crystallang/crystal:1.21.0-alpine`, static binaries
      `bin/server` and `bin/manage`, `XDG_CACHE_HOME=/app/cache` in both stages so `lucide sync`
      writes to `/app/cache`, `collectassets`; runtime stage Alpine with `ca-certificates` and
      `tzdata`, user `hedgerow` (uid 10001), volume `/app/data`, port 8000
- [ ] `.gitignore`; `THIRD_PARTY_NOTICES.md` (fonts OFL, Lucide ISC, Turbo and Stimulus MIT);
      `LICENSE` only if ADR-0019 is accepted, otherwise report that it is missing

> **Prompt:** Implement Phase 1.0 of docs/PLAN.md. Read AGENTS.md, docs/ARCHITECTURE.md and
> ADR-0002, 0005, 0013, 0014, 0015, 0016, 0019 and 0020 first. Start with the Marten project and
> both databases, then `/health`, then assets and layouts, then the test tooling, the container
> last. The design system in docs/design-system/ is the visual reference; copy its CSS, do not
> rewrite it. Done when `bin/test-all` and `bin/smoke-container` pass; tick the boxes, write the
> gate record, report what blocked you. Do not commit.

### Phase 1.1: Accounts and web security

Read first: ADR-0004, 0013, 0014, 0017.

Gate: `bin/test-all`.
- `spec/apps/accounts/registration_spec.cr`: every `HEDGEROW_REGISTRATION` mode with an empty and a
  non-empty users table; invitation valid, expired, used, revoked, missing; the first user is admin,
  the second is not; the stored token is a SHA-256 digest, never the token.
- `spec/apps/accounts/sessions_spec.cr`: sign in and out; session id rotates at sign-in; 30-day
  cookie with `HttpOnly`, `SameSite=Lax`; changing the password ends the user's other sessions;
  wrong password and unknown e-mail give the same message; `bin/manage set_password`.
- `spec/apps/accounts/settings_spec.cr`: theme `light`/`dark` renders `data-theme`, `system` omits
  it and renders both `theme-color` metas; locale `de` renders German; `Accept-Language: de` with
  no stored locale renders German.
- `spec/apps/accounts/admin_spec.cr`: non-admins get 404 on `/admin/*`; the last admin cannot be
  demoted or deleted; invitations create and revoke; deleting a user deletes their rows.
- `spec/security/`: `csrf_spec.cr` (every unsafe route without a token answers 403),
  `throttle_spec.cr` (both sign-in keys, sign-up, password), `client_ip_spec.cr` (forwarded-for
  trusted only from loopback or private peers, right-most non-proxy entry), `headers_spec.cr`
  (the exact CSP string from ADR-0017, the nonce equals the importmap script's, the other
  headers), `templates_spec.cr` (no `style=`, no `on…=` attribute and no `<script>` without
  `src` or the nonce, in template files and in rendered pages), `body_size_spec.cr` (2 MB).
- `e2e/accounts.spec.ts`: first sign-up becomes admin; admin creates an invitation, a second
  browser context signs up with the link; sign out; theme change persists over reload; German
  locale; `no-js-*` projects sign up and sign in; axe and screenshots of sign-in, sign-up,
  settings, admin users, admin invitations.

- [ ] `Accounts::User < MartenAuth::User` with `admin`, `theme`, `locale`; e-mail lower-cased and
      unique; `Accounts::Invitation`
- [ ] Sign-up (modes, first user admin inside one transaction, `?invite=`), sign-in, sign-out
      (`POST`); failed sign-in compares against a dummy hash
- [ ] `Accounts::RequireSignIn` and an admin check; `Accounts::ClientIP.resolve(peer, forwarded_for)`
      and `request.client_ip_address` (ADR-0017): behind Meridian's Caddy the socket peer is the
      proxy on a private network, so trust `X-Forwarded-For` only when the peer is loopback or
      private, and take its right-most valid address that is not itself loopback/private (Caddy
      appends the real client; entries a client sends are ignored); fall back to the first valid
      entry, then the peer. Specs cover a direct client, one proxy, a spoofed header and garbage
- [ ] `/settings` with theme, locale and password forms (`layouts/page.html`: one column, header
      with wordmark and "Back to reading"); `Accounts::LocaleMiddleware`
- [ ] `/admin/users`, `/admin/invitations`
- [ ] `bin/manage set_password <email>` (no echo)
- [ ] `Hedgerow::SecurityHeaders` middleware; `request_max_body_size`; throttle rules for
      `/sign-in`, `/sign-up`, `/settings/password`; request logging per ADR-0017
- [ ] `e2e/global-setup.ts` creates the admin and the three theme users; `e2e/pages.spec.ts`
      page walk started

> **Prompt:** Implement Phase 1.1 of docs/PLAN.md. Read AGENTS.md, docs/ARCHITECTURE.md and
> ADR-0004, 0013, 0014 and 0017 first. Build the user model and registration first, then sessions,
> then settings and admin pages, then the security middleware and its specs. Settings and admin
> pages use the one-column `layouts/page.html`, not the reading shell. Every string goes through
> `translate`, in English and German. Done when `bin/test-all` passes; tick boxes, write the gate
> record, report blockers. Do not commit.

### Phase 1.2: Fetching core

Read first: ADR-0008, 0009, 0010, 0011. No UI in this phase except the image proxy route.

Gate: `bin/test-all`.
- `spec/apps/fetching/safe_http_spec.cr`:
  - `SafeHTTP.public_address?` with one example per range in ADR-0009, IPv4-mapped IPv6
    (`::ffff:10.0.0.1`) and NAT64 (`64:ff9b::a00:1`);
  - IP literals: `http://2130706433/`, `http://0x7f000001/`, `http://0177.0.0.1/`,
    `http://127.1/`, `http://[::1]/` are all rejected;
  - a name the resolver hook maps to `[93.184.216.34, 10.0.0.5]` is rejected (any private address);
  - a name the hook maps to the fixture server's address is fetched with that name as `Host`,
    which proves the connection goes to the checked address;
  - fixture redirects to `http://127.0.0.1:1/`, `http://localhost/` and
    `http://169.254.169.254/latest/` are rejected; six redirects fail; credentials in the URL and
    schemes other than `http`/`https` fail; body over the limit, slow response and timeout fail;
  - the result has the final URL and the redirect chain; the User-Agent matches ADR-0008;
  - an ISO-8859-1 body is converted; a UTF-8 body with umlauts and emoji comes back byte-identical
    (the spike's bug).
- `spec/hedgerow/no_http_client_spec.cr`: no file in `src/` except `safe_http.cr` mentions
  `HTTP::Client`.
- `spec/apps/fetching/feed_parser_spec.cr`: RSS 2.0, RSS 1.0, Atom, JSON Feed 1.0 and 1.1 fixtures
  give the same struct; guid fallbacks (ADR-0006); relative URLs; dates in RFC 822 (with named and
  numeric zones), RFC 3339 and missing; image from `media:thumbnail`, `media:content`, enclosure,
  first `<img>`; an external entity and a billion-laughs document do not expand; HTML is "not a
  feed".
- `spec/apps/fetching/discovery_spec.cr`: each step of ADR-0008's order, and the `www.` retry.
- `spec/apps/fetching/sanitizer_spec.cr`: the XSS corpus in `spec/fixtures/xss/` (one file per case:
  at least `<script>`, `<img onerror>`, `javascript:` with tabs, newlines and entities in the scheme,
  `data:` URLs, `<svg><script>`, MathML, `<style>`, `<meta http-equiv=refresh>`, `<form>`,
  `<iframe srcdoc>`, `<base>`, `<object>`, unclosed and nested tags, `style=` attributes, `srcset`)
  leaves none of the forbidden elements, attributes or schemes; allowed markup survives; `h1`
  becomes `h2`; links get `rel` and `target`; images become `/img/` URLs with `loading` and
  `decoding`; 1×1 images are removed; card summary is plain text, 300 characters.
- `spec/apps/reader/image_proxy_spec.cr`: signed-in plus valid signature streams the fixture image
  with the headers from ADR-0011; bad signature, signed-out, non-image content type and an SSRF
  target each answer 404; the SVG response carries the sandbox CSP; the `/img/*` throttle.

- [ ] `Fetching::SafeHTTP` (per-call options `https_only`, `allow_private`, `max_redirects`,
      `max_bytes`; resolver hook; `allow_loopback_for_specs!`)
- [ ] `Fetching::FeedParser` and its fixtures in `spec/fixtures/feeds/` (synthetic)
- [ ] `Fetching::Discovery`
- [ ] `Fetching::Sanitizer.clean` and `Fetching::Sanitizer.summary`; XSS corpus
- [ ] `Reader::ImageURL` (sign, verify; key from `HMAC-SHA256(secret, "hedgerow/image-proxy/v1")`)
      and `Reader::ImageProxyHandler` at `/img/<sig>/<b64>`; throttle rule

> **Prompt:** Implement Phase 1.2 of docs/PLAN.md. Read AGENTS.md and ADR-0008, 0009, 0010 and
> 0011 first. Write the SSRF specs before SafeHTTP and the XSS corpus before the sanitizer; both
> are security boundaries, so do not loosen a spec to make it pass. Use only the standard library,
> lexbor and the pinned sanitize shard. No feed models yet. Done when `bin/test-all` passes; tick
> boxes, write the gate record, report blockers. Do not commit.

### Phase 1.3: Feeds, subscriptions and the worker

Read first: ADR-0005, 0006, 0007, 0008, 0017 (OPML limits), `docs/ARCHITECTURE.md` "Data model".

Gate: `bin/test-all`. This phase adds forms but no reading UI; its browser tests come in 1.5.
- `spec/apps/feeds/models_spec.cr`: migrations create the tables and indexes from
  `docs/ARCHITECTURE.md` on both databases; unique constraints hold.
- `spec/apps/feeds/ingest_spec.cr`: a new entry creates one `user_entries` row per subscriber; the
  same guid with new content updates the entry and leaves read and star state alone; every
  `user_entries.feed_id` and `published_at` equals its entry's; missing dates and future dates use
  first sight; a guid over 512 characters is stored as `sha256:<hex>`; content is sanitized.
- `spec/apps/feeds/subscribe_spec.cr`: subscribing by site URL and by feed URL; two users
  subscribing to one URL share one feed row and cause one fetch (fixture server count); the newest
  10 existing entries are unread, the rest read; unsubscribing keeps starred rows; error messages
  for not-a-feed, unreachable and blocked addresses (one generic text for every blocked address).
- `spec/apps/fetching/worker_spec.cr`: two claims on one feed, exactly one succeeds; an expired lock
  can be claimed; every row of ADR-0008's back-off table via fixture routes; `If-None-Match` sent
  and 304 handled; 301 and 308 move `feeds.url`, 302 and 307 do not, a move onto an existing
  feed's URL does not; 410 deactivates; never two requests to one host at a time; the daily
  cleanup deletes an unused feed and keeps a used one; `HEDGEROW_WORKER=external` starts no loop
  in the web process.
- `spec/apps/feeds/opml_spec.cr`: import with folders; 2,001 outlines and 4 nesting levels are
  refused with a message; an external entity does not expand; duplicates and invalid URLs are
  counted as skipped; export then import into a new user gives the same subscriptions, folders and
  titles.
- `spec/apps/feeds/handlers_spec.cr`: add, edit (title, folder), refresh, unsubscribe, folder
  create, rename and delete, OPML import and export; another user's subscription or folder id
  answers 404; throttle rules for `/feeds/new` and `/opml/import`.
- `spec/apps/feeds/resanitize_spec.cr`: `bin/manage resanitize` rewrites stored content.

- [ ] Models and migrations: `feeds`, `entries`, `folders`, `subscriptions`, `user_entries`
      (Stage 1 columns only)
- [ ] `UserEntry#mark_read!`, `#mark_unread!`, `#star!`, `#unstar!` and `UserEntry.mark_all_read!`
      (they touch `updated_at`; ADR-0018)
- [ ] `Feeds::Ingest`, `Feeds::Subscribe` (inline fetch, 10 s), `Feeds::Unsubscribe`
- [ ] `Fetching::Worker` (loop, claim, concurrency, per-host serialization, back-off, moves, 410,
      daily cleanup), started inline by the server or by `bin/manage worker`
- [ ] `Feeds::Opml` import and export
- [ ] Pages in `layouts/page.html`: `/feeds/new` (URL field; when discovery finds several feeds,
      a choice), `/feeds/<id>/edit` (title, folder, refresh, last error and last success, unsubscribe
      behind a confirmation `popover`), `/folders/new`, `/folders/<id>/edit`, `/opml` (import form,
      export link). After adding a feed the handler redirects to `/feeds/<id>`; that page arrives
      in 1.4, until then the spec checks only the `Location` header
- [ ] `bin/manage resanitize`

> **Prompt:** Implement Phase 1.3 of docs/PLAN.md. Read AGENTS.md, docs/ARCHITECTURE.md and
> ADR-0005, 0006, 0007, 0008 and 0017 first. Order: models and migrations, `Feeds::Ingest`,
> subscribe and unsubscribe, the worker, OPML, then the forms. Every query for user data starts
> from `request.user`. No raw SQL outside `queries.cr`, and only portable SQL there. Do not build
> lists or the reader. Done when `bin/test-all` passes; tick boxes, write the gate record, report
> blockers. Do not commit.

### Phase 1.4: App shell and opening articles

Read first: ADR-0002, 0003, 0013, 0015, `docs/design-system/README.md` and `demo.html` (v0.2).

Gate: `bin/test-all`.
- `spec/apps/reader/lists_spec.cr`: `/unread`, `/starred`, `/today`, `/all`, `/feeds/<id>`,
  `/folders/<id>` and `?show=all` return the right entries for the signed-in user only, newest
  first; `/` redirects to `/unread`; another user's feed or folder answers 404.
- `spec/apps/reader/entry_spec.cr`: an entry URL renders the whole shell with the entry, the card
  has `aria-current="true"`, the shell has `data-mobile-view="reader"`; a plain `GET` marks it
  read; `Sec-Purpose: prefetch`, `X-Sec-Purpose: prefetch` and `X-Hedgerow-Precache: 1` do not;
  an entry the user has no row for answers 404.
- `spec/apps/feeds/queries_spec.cr`: sidebar counts per feed and folder on both databases.
- `spec/security/templates_spec.cr` extended: `|safe` appears only in `reader/_reader.html`.
- `e2e/shell.spec.ts`, in every project:
  - column count: 3 at 1440 and 1200 px, 2 at 1199 and 768 px, 1 at 767 and 390 px;
  - tablet and phone: the sidebar opens as a popover from its button and closes on navigation;
    phone: bottom navigation in lists, none in the reader;
  - ADR-0003: click a card, the URL becomes the entry URL, the reader shows it, the card is
    current and dimmed, the sidebar count drops by one; reload shows the same state; a deep link
    in a fresh context shows it; the back button returns to the list (on the phone, the back link
    does too);
  - empty states: a user without feeds, with no unread entries, with nothing starred;
  - theme: the HTML response for the `dark@` user already contains `data-theme="dark"` (no script
    sets it), `desktop-system-dark` renders dark without the attribute; the sidebar landscape
    shows the matching artwork and the other file is not fetched;
  - axe and screenshots: `unread`, `entry`, `starred-empty`, `no-feeds`, `unread-empty`,
    `drawer-open` (tablet and phone).

- [ ] `layouts/app.html` from `demo.html` (prefix `app-`), three breakpoints, sidebar as `popover`
      below 1200 px, bottom navigation below 768 px
- [ ] `feeds/_sidebar.html` (scopes with counts, folders as `<details>`, feeds with counts and the
      problem flag from 10 failures, add-feed and OPML links, settings link, theme form, landscape
      artwork light and dark) and the `/sidebar` route for frame reloads
- [ ] `src/apps/feeds/queries.cr` for the sidebar counts
- [ ] `reader/_list.html` (frame `article_list`, first 30 entries, filter chips "Unread" and "All"
      for feeds and folders), `reader/_card.html` (unread dot, title, feed, relative time,
      summary, optional thumbnail through `/img/` with `aspect-ratio` and lazy loading; no stock
      image when there is none)
- [ ] `reader/_reader.html` (frame `article_reader`: title, feed, author, date, toolbar with the
      link to the original, content with `lang`; empty state). Star and mark-unread buttons come
      in 1.5
- [ ] Empty states with `empty-feeds.svg`, `empty-inbox.svg`, `empty-saved.svg`
- [ ] Routes and handlers from ADR-0003; mark read on open with the prefetch exemptions
- [ ] Stimulus `list-state` controller (ADR-0003)
- [ ] Relative-time helper with locale (ADR-0014)

> **Prompt:** Implement Phase 1.4 of docs/PLAN.md. Read AGENTS.md, docs/ARCHITECTURE.md,
> ADR-0002, 0003, 0013 and 0015, and the design system's README and demo.html first. Build the
> layout from demo.html's markup, then the sidebar, list and reader as server-rendered pages that
> work without JavaScript, then add the Turbo frames and the `list-state` controller. No state is
> held only in the browser. Done when `bin/test-all` passes; tick boxes, write the gate record,
> report blockers. Do not commit.

### Phase 1.5: Reading actions, feed management in the browser, the full page matrix

Read first: ADR-0002, 0003, 0006, 0020.

Gate: `bin/test-all`. After it passes, `tmp/screenshots/` holds every page of `e2e/pages.spec.ts`
for every project.
- `spec/apps/reader/actions_spec.cr`: star, unstar, mark unread, mark read for one entry; mark all
  read for each scope marks only entries up to the `up_to` cursor (an entry ingested after the page
  loaded stays unread); each action on another user's entry answers 404; after a no-JS post the
  redirect goes back to the page the form came from (same-origin path only).
- `spec/apps/reader/pagination_spec.cr`: cursor `before=<published_at>,<id>` pages through 75
  entries with equal timestamps without gaps or repeats, on both databases.
- `e2e/reading.spec.ts`: star in the reader (`aria-pressed` flips, Starred count changes), mark
  unread (back to the list, card undimmed), mark all read with the confirmation popover, scroll
  loads the next page, "Load more" without JavaScript, keyboard `j`, `k`, `s`, `m`, `o` and the
  `?` help dialog, focus stays visible and in order after each Turbo update, the list keeps its
  scroll position after opening an entry.
- `e2e/feeds.spec.ts`: add a fixture feed by site URL, choose between two discovered feeds, rename,
  move to a folder, refresh, OPML import (fixture file) and export (download parses as OPML),
  unsubscribe through the popover.
- `e2e/no-js.spec.ts` (`no-js-*` projects): sign in, add feed, open entry, star, mark unread, mark
  all read, sign out (ADR-0020).
- `e2e/pages.spec.ts`: every page so far (sign-in, sign-up, unread, entry, starred, today, all,
  feed, folder, every empty state, drawer open, add feed, feed edit, folder edit, OPML, settings,
  admin users, admin invitations, 404) in every project: axe passes, screenshot written.

- [ ] Forms and handlers: `/entries/<id>/star`, `/unstar`, `/unread`, `/read` and
      `<scope>/mark-read` (`up_to` cursor) — all `POST`, CSRF, redirect back
- [ ] Star button states from the design system (pressed, not pressed, pending via `aria-busy`
      during submission, error message on failure); mark unread navigates to the scope URL
      (`data-turbo-frame="_top"`)
- [ ] Cursor pagination with a lazy `turbo-frame` and a "Load more" link
- [ ] Stimulus `keyboard` controller and its help `<dialog>`
- [ ] Browser coverage for the feed pages from 1.3
- [ ] `e2e/pages.spec.ts` complete for Stage 1

> **Prompt:** Implement Phase 1.5 of docs/PLAN.md. Read AGENTS.md, docs/ARCHITECTURE.md and
> ADR-0002, 0003, 0006 and 0020 first. Build each action as a form that works without JavaScript
> first, then check it under Turbo. The state-changing methods already exist on `UserEntry`; call
> them, do not write new updates. Finish with the page walk and look at the screenshots yourself:
> report anything that differs from docs/design-system/demo.html. Done when `bin/test-all`
> passes; tick boxes, write the gate record, report blockers. Do not commit.

### Phase 1.6: Deploy and documentation

Read first: ADR-0016, 0017, 0019.

Gate: `bin/test-all`, `bin/smoke-container` (extended) and
`meridian plan --config .meridian/deploy.example.yml` plus the same for
`deploy.postgres.example.yml`, all passing. Nothing is deployed in this phase unless the owner
asks; the manual checks of ADR-0016 are recorded as "not run" until then.
- `bin/smoke-container` now also: starts the image with SQLite and
  `HEDGEROW_ALLOW_PRIVATE_NETWORKS=true` (so it can reach the fixture server on the host), runs
  `e2e/container.spec.ts` against it (first user signs up, adds a fixture feed, sees entries,
  sign-out), restarts the container and checks the data survived; then starts `deploy/compose.yml`
  (Hedgerow and PostgreSQL) and runs the same spec; then the same with `HEDGEROW_WORKER=external`
  and a second container running `bin/manage worker`.

- [ ] `README.md`: what Hedgerow is, screenshots (from `tmp/screenshots/`, copied to
      `docs/screenshots/`), the three ways to run it (one container, `deploy/compose.yml`,
      Meridian), the variable table from ADR-0016, first user and invitations, `set_password`,
      backups (SQLite `.backup` and `pg_dump`), upgrading, HSTS at the proxy, reading LAN feeds
      with `HEDGEROW_ALLOW_PRIVATE_NETWORKS`, what is not there (e-mail, search, sync API)
- [ ] `deploy/compose.yml` for self-hosting with PostgreSQL (the root `compose.yml` stays the
      development database)
- [ ] `.meridian/deploy.example.yml` (SQLite volume in both roles) and
      `.meridian/deploy.postgres.example.yml` (PostgreSQL accessory); `before_start` migration
      hook; `.meridian/deploy.yml` git-ignored
- [ ] `e2e/container.spec.ts` and the extended `bin/smoke-container`
- [ ] `docs/screenshots/` with one light and one dark screenshot per viewport

> **Prompt:** Implement Phase 1.6 of docs/PLAN.md. Read AGENTS.md and ADR-0016, 0017 and 0019
> first. Use Meridian's docs at https://meridian-deploy.dev (deploy.yml reference and the Marten
> recipes) for the example
> configs, and validate them with `meridian plan`; never run `meridian deploy` unless the owner
> asks in this session. Write the README for a self-hoster who has never seen Crystal. Done when
> the gate commands pass; tick boxes, write the gate record, report blockers. Do not commit.

---

## Stage 2: Full-text reader

### Phase 2.1: Extraction engine

Read first: ADR-0010, 0012, `docs/spike-readability.md`, `docs/spike/own_extractor.cr`.

Gate: `bin/test-all`.
- `spec/apps/extraction/readability_spec.cr` over `spec/fixtures/extraction/<case>/` (synthetic
  pages written for the repo: `page.html`, `expected.txt` with sentences that must appear,
  `absent.txt` with boilerplate that must not). At least: a plain blog post; a news article with
  navigation, related links, comments and a cookie banner; a page styled with utility CSS classes
  (`md:flex`, `[&_p]:mt-4`, `w-1/2`, `overflow-hidden`) holding code blocks (deviation 1); an
  article whose code blocks and data table sit in a link-heavy block (deviation 2); an ISO-8859-1
  page with umlauts; a page with no article (under 200 characters, `failed`). Every case: all
  `expected.txt` lines present, no `absent.txt` line present, output passes the sanitizer
  unchanged.
- `spec/apps/extraction/paywall_spec.cr`: JSON-LD `isAccessibleForFree` as `false`, `"False"` and
  inside `@graph` means paywalled; `true` or absent does not.
- `spec/apps/extraction/robots_spec.cr`: `Disallow`, `Allow` precedence, wildcards and `$`,
  the `Hedgerow` group over `*`, a missing robots.txt allows, a 5xx disallows, a 24 h cache.

- [ ] `src/apps/extraction/readability.cr` from `docs/spike/own_extractor.cr`, with the Apache-2.0
      notice; `THIRD_PARTY_NOTICES.md` updated
- [ ] `Extraction::Paywall`
- [ ] `Extraction::Robots` (fetch through `SafeHTTP`, cache in `Marten.cache` for 24 h)
- [ ] Fixtures (synthetic or freely licensed only)

> **Prompt:** Implement Phase 2.1 of docs/PLAN.md. Read AGENTS.md, ADR-0010 and 0012,
> docs/spike-readability.md and docs/spike/own_extractor.cr first. Start from the spike file, keep
> its two deviations, and write the fixtures before changing the algorithm. Never add real
> articles to the repository. No pipeline or UI yet. Done when `bin/test-all` passes; tick boxes,
> write the gate record, report blockers. Do not commit.

### Phase 2.2: Pipeline, reader states, reading typography

Read first: ADR-0007, 0012, the design system's typography section.

Gate: `bin/test-all`.
- `spec/apps/extraction/pipeline_spec.cr`: `auto` extracts a summary-only entry and not a full one
  (1,000-character rule); `always` and `never`; robots disallow gives `blocked`; 401, 402 and 403
  give `paywalled`; a JSON-LD paywall gives `paywalled` with no text stored even though the page
  contains the article; under 200 characters gives `failed`; success stores sanitized HTML; two
  users, one fetch; one host at a time in the worker.
- `spec/apps/reader/full_text_spec.cr`: "Load full text" (`POST`) extracts and redirects back; the
  lazy frame extracts a pending entry inside the request with a 10 s limit.
- `e2e/fulltext.spec.ts`: a summary-only fixture feed shows the full text after the lazy frame
  loads; each reader state shows its label and the link to the original; the subscription's
  "Full text" setting changes behaviour; reading text is Source Serif 4, at most 710 px wide,
  19.5 px on desktop and 18 px on the phone; axe and screenshots of every reader state.

- [ ] Migration: `entries.extracted_html`, `extraction_status`, `extracted_at`;
      `subscriptions.full_text`
- [ ] Ingest marks entries `pending` per ADR-0012; the worker extracts pending entries
- [ ] `/entries/<id>/full-text` (`GET` frame, `POST` load); reader states
- [ ] "Full text" select on `/feeds/<id>/edit`
- [ ] `reader.css` typography from the design system; `resanitize` covers `extracted_html`

> **Prompt:** Implement Phase 2.2 of docs/PLAN.md. Read AGENTS.md, docs/ARCHITECTURE.md and
> ADR-0007 and 0012 first. The extraction worker uses the same claim pattern as feed fetching;
> do not add a queue. Never show extracted text for a paywalled page. Done when `bin/test-all`
> passes; tick boxes, write the gate record, report blockers. Do not commit.

---

## Stage 3: Mobile PWA

### Phase 3.1: Install and service worker

Read first: ADR-0021, 0017 (CSP), 0002.

Gate: `bin/test-all`.
- `spec/apps/pwa/manifest_spec.cr`: fields from ADR-0021; icons exist with the stated sizes.
- `spec/apps/pwa/service_worker_spec.cr`: `/sw.js` has `Cache-Control: no-cache` and its cache name
  contains the asset manifest hash.
- `e2e/pwa.spec.ts` (Chromium): the service worker registers and controls the page after a
  reload; assets and `/img/` responses come from the cache on the second load; a navigation
  falls back to the cached page and then to `/offline` when the network is cut; old caches are
  deleted when the hash changes.

- [ ] `/manifest.webmanifest`, icons rendered once from `brand-leaf.svg` and committed,
      `apple-touch-icon`
- [ ] `/sw.js` (plain JavaScript, rules from ADR-0021), `/offline`
- [ ] Registration in the Stimulus `offline` controller; ADR-0002's controller list already names it

> **Prompt:** Implement Phase 3.1 of docs/PLAN.md. Read AGENTS.md and ADR-0002, 0017 and 0021
> first. No Workbox and no build step. Keep the CSP from ADR-0017 unchanged. Done when
> `bin/test-all` passes; tick boxes, write the gate record, report blockers. Do not commit.

### Phase 3.2: Offline reading and the replay queue

Read first: ADR-0003, 0021.

Gate: `bin/test-all`.
- `spec/apps/reader/precache_spec.cr`: `X-Hedgerow-Precache: 1` never marks read (guards ADR-0003).
- `e2e/offline.spec.ts`: after a list loads online, its first 20 unread entries and their images are
  cached; with `context.setOffline(true)` they open, the banner shows, and the saved count is right;
  starring and opening offline are queued and, back online, the server state matches; the queue
  survives a reload; at most 200 entry pages are kept.

- [ ] Precache in the service worker on a message from the `offline` controller
- [ ] IndexedDB queue and replay (online event, page load, Background Sync where present)
- [ ] Offline banner and saved-article count (in the sidebar footer)

> **Prompt:** Implement Phase 3.2 of docs/PLAN.md. Read AGENTS.md and ADR-0003 and 0021 first.
> The server stays the source of truth: offline changes are replayed through the same POST routes,
> with the CSRF header. Done when `bin/test-all` passes; tick boxes, write the gate record, report
> blockers. Do not commit.

### Phase 3.3: Reading position and touch

Read first: ADR-0021, 0017.

Gate: `bin/test-all`.
- `spec/apps/reader/position_spec.cr`: `POST /entries/<id>/position` stores anchor and progress,
  rejects out-of-range values, needs CSRF, answers 404 for another user's entry; last write wins.
- `e2e/position.spec.ts`: scroll an entry to about 40 % on the phone project, open it in a desktop
  context of the same user: the same block is at the top and "Continued at 40 %" is announced;
  `<progress>` shows the value in the card.
- `e2e/touch.spec.ts` (phone): a horizontal swipe of 80 px or more goes to the next entry; a
  vertical swipe, a short one and one starting within 24 px of the edge do nothing; the toolbar
  hides on scrolling down and returns on scrolling up; with `prefers-reduced-motion` nothing
  animates.

- [ ] Migration: `user_entries.reading_anchor`, `reading_progress`, `position_updated_at`
- [ ] Position handler; Stimulus `reading-position` (with toolbar hiding) and `swipe` controllers
- [ ] `data-reading-anchor` rendered by the server; live region

> **Prompt:** Implement Phase 3.3 of docs/PLAN.md. Read AGENTS.md and ADR-0017 and 0021 first.
> Positions are block indexes, not pixels. Use `fetch` with `keepalive` and the CSRF header,
> never `sendBeacon`. Done when `bin/test-all` passes; tick boxes, write the gate record, report
> blockers. Do not commit.

### Phase 3.4: Device verification and iOS documentation

Read first: ADR-0021.

Gate: `bin/test-all` including a new `phone-webkit` Playwright project that runs the phone suites
in WebKit, **and** the device table in `docs/device-checks.md` filled for a current iPhone, a
current iPad and a current Android phone, every row "works" or "documented limit", each with the
date and OS version. The table needs a person with the devices: the agent prepares it and stops.

- [ ] `phone-webkit` project in `playwright.config.ts`
- [ ] `docs/device-checks.md`: install, sign-in inside the installed app, offline open, offline
      star and replay, reading position across devices, swipe, toolbar, storage eviction note,
      EU behaviour
- [ ] README section "Installing on iPhone and iPad" with only verified statements

> **Prompt:** Implement Phase 3.4 of docs/PLAN.md. Read AGENTS.md and ADR-0021 first. Add the
> WebKit project and fix what it finds. Write docs/device-checks.md as a checklist with empty
> result columns, then stop and ask the owner to run it on real devices; do not mark rows from
> emulation. Do not commit.

---

## Stage 4: Bring your own AI (after the MVP)

Starts only on the owner's go-ahead. Read ADR-0022 completely before any phase. A spec renders
every page for a user without a provider and asserts that no element with the class `app-ai`
exists; every AI element carries that class.

The fake providers live in the fixture server: `/fake-openai/v1/models`,
`/fake-openai/v1/chat/completions`, `/fake-anthropic/v1/models`, `/fake-anthropic/v1/messages`,
answering with recorded responses from `spec/fixtures/ai/`. Under `allow_loopback_for_specs!` the
fixture server's exact origin is also exempt from `https_only`; a spec proves that every other
`http://` URL is still refused.

### Phase 4.1: Provider settings and adapters

Gate: `bin/test-all`.
- `spec/apps/ai/keys_spec.cr`: the stored value is not the key; it decrypts with the derived key; a
  changed byte fails to decrypt and the settings page asks for the key again; a changed
  `HEDGEROW_SECRET_KEY` gives the same message.
- `spec/apps/ai/no_leak_spec.cr`: with a saved key, a failing provider call (401 with the key echoed
  in the body) leaves the key in no log line (captured `Log` backend), no response body and no
  stored `last_error`; strings that look like keys are `[redacted]`.
- `spec/apps/ai/network_spec.cr`: `http://`, private, loopback (other than the fixture origin),
  link-local and a name resolving to a private address are refused at save and at request time
  with the one message from ADR-0022; a redirect is not followed; `HEDGEROW_ALLOW_PRIVATE_NETWORKS
  =true` changes nothing.
- `spec/apps/ai/clients_spec.cr`: both adapters build the request from ADR-0022 §3 (no
  `temperature`, `top_p`, `top_k`, thinking, tools or beta headers), parse text and usage, map
  each error class; `/models` lists models.
- `spec/apps/ai/feature_switch_spec.cr`: `HEDGEROW_AI=disabled` hides the section and every `/ai/*`
  route answers 404; `bin/manage ai_forget_keys` deletes all keys.
- `e2e/ai-settings.spec.ts`: choose a preset, save a key, the field is empty afterwards and shows
  "A key is saved"; "Test connection" lists the fake provider's models; remove the key; axe and
  screenshots.

- [ ] Re-check each provider's current API documentation (OpenAI, Mistral, Anthropic) and record
      the response fixtures; note any difference from ADR-0022 and stop if it changes the decision
- [ ] Migrations: `ai_providers`, `ai_usage_days`
- [ ] `Ai::Client` with `OpenAICompatible` and `Anthropic`; key encryption; redaction
- [ ] Settings section, presets, model list, test connection, remove; privacy notice text
- [ ] `HEDGEROW_AI`, `HEDGEROW_AI_REQUESTS_PER_HOUR`, `bin/manage ai_forget_keys`; ADR-0016 table
- [ ] README sections "Using a self-hosted model" and "AI and your data"

### Phase 4.2: Summary and translation

Gate: `bin/test-all`.
- `spec/apps/ai/plain_text_spec.cr`: stored HTML becomes lines (headings, paragraphs, list items,
  code); cutting happens at a block boundary and reports the percentage used.
- `spec/apps/ai/summary_spec.cr` and `translation_spec.cr`: the request carries title, URL and text
  between delimiters after the system prompt; the result is stored per user and reused without a
  second request; "Regenerate" asks again; another user never sees it; `max_tokens` cut-off and
  refusal show their messages; the 61st request in an hour and a reached monthly cap are refused.
- `spec/apps/ai/render_spec.cr`: output containing `<script>`, `<img>`, links, and Markdown links is
  rendered as escaped text; paragraphs, `-`/`1.` lists and `**bold**` render as HTML.
- `e2e/ai-reader.spec.ts`: summarize and translate with the fake provider, with Turbo (frame
  `ai_result`, button busy) and without JavaScript; the first press shows the privacy notice; the
  label "Generated by <model> via <host>"; axe and screenshots.

- [ ] Migration: `ai_results`
- [ ] `Ai::PlainText`, prompts, `Ai::Render`
- [ ] Buttons and `POST /entries/<id>/ai/summary|translation`; usage counting; limits

### Phase 4.3: Ask about this article

Gate: `bin/test-all` with `spec/apps/ai/ask_spec.cr` (only the last 6 turns are sent; clearing
works; per user) and `e2e/ai-ask.spec.ts` (ask, follow-up, clear, without JavaScript too).

- [ ] Migration: `ai_messages`
- [ ] Question form under the article, frame `ai_conversation`, `POST /entries/<id>/ai/ask` and
      `/ai/clear`

### Phase 4.4: Smart filters

Gate: `bin/test-all` with `spec/apps/ai/smart_filters_spec.cr`: only entries ingested after the
filter was switched on and in its scope are classified; exactly `match` (trimmed, any case) acts,
anything else does not; actions go through `UserEntry#mark_read!` / `#star!`; at most 5 active
filters; the 201st entry of a day is skipped and counted; undo reverses the action; runs older than
30 days are deleted; nothing runs with `HEDGEROW_AI=disabled` or without a provider. And
`e2e/ai-filters.spec.ts`: create a filter (the opt-in notice names the scope), refresh a fixture
feed, the activity list shows the run, undo.

- [ ] Migrations: `smart_filters`, `smart_filter_runs`
- [ ] Filter settings, activity page with undo
- [ ] Worker step after ingest; daily cap; cleanup

> **Prompt for every Stage 4 phase:** Implement Phase 4.N of docs/PLAN.md. Read AGENTS.md,
> docs/ARCHITECTURE.md, ADR-0009 and all of ADR-0022 first. Every AI request goes through
> `Fetching::SafeHTTP` with `https_only: true`, `allow_private: false`, `max_redirects: 0`; never
> log a key or a request body; treat model output as untrusted text. A user without a provider must
> not see any trace of the feature. Done when `bin/test-all` passes; tick boxes, write the gate
> record, report blockers. Do not commit.
