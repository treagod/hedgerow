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
1. `bin/test-all` passes (both databases; full Playwright matrix on SQLite, functional subset on
   PostgreSQL, ADR-0020).
2. Every new user-visible string exists in `src/locales/en.yml` and `de.yml` (ADR-0014).
3. Every new unsafe route is in the list in `spec/security/csrf_spec.cr` (ADR-0017).
4. Every new page is in the page walk of `e2e/pages.spec.ts` (axe in both themes, screenshots).
5. Every new environment variable is in the table in ADR-0016 and in `README.md`.
6. No inline `<script>`, `style="…"` or `on…=` attribute; `spec/security/templates_spec.cr` checks it.
7. The phase's boxes are ticked and the gate record is written.

### Test commands
| Command | What it runs |
| --- | --- |
| `bin/test-all` | `crystal spec` on SQLite, `crystal spec` on PostgreSQL (port 5434 from the root `compose.yml`), then Playwright: every project against a SQLite server, `desktop-light` and `no-js-desktop` against a PostgreSQL server (ADR-0020). Stops at the first failure and names the backend. Screenshots only on the SQLite run. |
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
  `colorScheme: "dark"`), `no-js-desktop` and `no-js-phone`; Stage 3 adds `phone-webkit`.
  `bin/e2e-server` resets the e2e database, migrates, runs `bin/manage create_admin
  admin@example.test --password-stdin` and starts the server on port 8100 with
  `HEDGEROW_REGISTRATION=open`. `e2e/global-setup.ts` signs up the users `light@example.test`,
  `dark@example.test` and `system@example.test` (theme set through `/settings`) and stores one
  `storageState` per user, the admin's included. Helpers in `e2e/support/`:
  `checkA11y(page)` (axe, `wcag2aa`, fails on any violation), `shot(page, name)` (writes
  `tmp/screenshots/<project>/<name>.png` when `E2E_SCREENSHOTS=1`), `addFixtureFeed(page, path)`.

---

## Stage 1: RSS basics and the full app shell

### Phase 1.0: Skeleton

Read first: ADR-0002, 0005, 0013, 0014, 0015, 0016, 0019, 0020, 0024, 0025 (SQLite space).

Before this phase: the owner has run the token contrast check of ADR-0020 over the design system.
If it has not been run, run it first and report the result instead of starting.

Gate: `bin/test-all` and `bin/smoke-container` pass.
- `spec/hedgerow/health_spec.cr`: `GET /health` answers 200 `ok` after a `SELECT 1`, 503 when the
  database is unreachable.
- `spec/hedgerow/settings_spec.cr`: `DATABASE_URL` with and without `DATABASE_PASSWORD`; SQLite
  options from the query string; production boot without `HEDGEROW_SECRET_KEY` or
  `HEDGEROW_ALLOWED_HOSTS` raises with a message naming the variable; a new SQLite database has
  `PRAGMA auto_vacuum` = incremental (ADR-0025); boot on SQLite older than 3.37 raises with a
  message naming the version (ADR-0005).
- `spec/hedgerow/i18n_spec.cr`: `en.yml` and `de.yml` have the same keys (framework keys in
  `de.yml` exempt, but they must exist in the framework's English catalogue, ADR-0014); no template in
  `src/apps/*/templates` or `src/templates` has literal text outside `{% translate %}` (regex).
- `e2e/smoke.spec.ts`: `/sign-in` renders the auth layout (leaf mark, wordmark, heading) in every
  project; in `-dark` projects (via `colorScheme`, no user yet) the body background is the dark
  canvas token; every request goes to the app's own origin; fonts load (`document.fonts.check`);
  axe passes; screenshot `sign-in`.
- `bin/smoke-container`: builds the image with Podman, runs it with a fresh volume and
  `--read-only --tmpfs /tmp`, waits for `/health` to say `ok` over plain HTTP (exempt from the
  HTTPS rule, ADR-0024), asserts the process user is not root (`podman exec … id -u`), stops and
  removes it.

Gate passed (2026-11-19): `bin/test-all` — SQLite 20 examples, PostgreSQL 20 examples, Playwright 11 passed (9 SQLite + 2 PostgreSQL), 0 failed; `bin/smoke-container` — static Alpine image (83.8 MB, `uid 10001`, `--read-only --tmpfs /tmp`, `/health` `200 ok`, fingerprinted `font/woff2` & `text/javascript`, readable Lucide cache without build caches, `/app/LICENSE` & `/app/THIRD_PARTY_NOTICES.md`, rejects missing `HEDGEROW_SECRET_KEY`).
Gate re-run by the reviewer after fixes (2026-11-20): `bin/test-all` — SQLite 24 examples, PostgreSQL 24 examples, Playwright 11 passed (9 SQLite + 2 PostgreSQL), 0 failed, 38 s; `bin/smoke-container` — passed, 4 min 13 s (release build of both binaries, shards layer cached), image 83.9 MB, static binaries, `uid 10001`, `/sign-in` with 4 stylesheets, 6 fonts (2 preloaded, same URLs as the CSS) and 4 module scripts all 200 with the right content type.
Notes for later phases:
- `marten` is pinned to `main` commit `b4937ace4f8daf7d177d31b9c0431bcb26164680` via `shard.yml` + `shard.override.yml` (required by Crystal Shards because `marten_turbo`/`marten_lucide`/`marten_auth` declare semver ranges); the unmerged query-parameter template crash fix (`6179eb89`, PR #448) is copied exactly into `src/ext/marten_query_params_template_fix.cr` with Marten's own specs in `spec/hedgerow/query_params_template_fix_spec.cr` (ADR-0002). When #448 is merged: re-pin, delete both files.
- `Hedgerow::App` is registered last in `config.installed_apps` so its nonce-aware `{% importmap %}` tag (no arguments) overrides `MartenImportmap::App`'s default tag and emits an external `<script type="module" src="...">` instead of a second inline `<script>`; `spec/hedgerow/sign_in_spec.cr` checks the rendered page has exactly one inline script.
- `Containerfile` installs `gmp-static` alongside `sqlite-dev`/`sqlite-static` for static linking on Alpine 3.22, copies only `/app/cache/marten-lucide` (not `/app/cache/{crystal,shards}`) into the runtime stage, and rewrites relative `url("../...")` references across collected `css/*.css` stylesheets to fingerprinted manifest URLs. Phase 1.2 will add `libxml2-dev`/`libxml2-static` if needed for static `sanitize`.
- `e2e/support/a11y.ts` skips `axe.run()` on `no-js-*` projects (`javaScriptEnabled === false`) because Chromium does not fire `setTimeout` inside `page.evaluate`; all other assertions still run on `no-js-*`. The owner approved this on 2026-11-19; ADR-0020 lists it as an exception.
- `bin/test-all` needs Node 20+ and `psql` (for `bin/e2e-server`'s PostgreSQL reset) on `PATH`; `.nvmrc` pins Node 22 for nvm users.
- `bin/smoke-container` fetches `/sign-in` and every stylesheet, font (preloaded and in the CSS) and module script it loads, and fails on anything but 200 with the right content type. Phase 1.1 must add `HEDGEROW_INSECURE_HTTP=true` to its `podman run` once production refuses plain HTTP (ADR-0024).

- [x] Project from `marten new project hedgerow`, reshaped to the layout in `docs/ARCHITECTURE.md`;
      `shard.yml` with the pins from ADR-0002 (record the exact Marten commit in `shard.yml`),
      `shard.lock` kept
- [x] `config/settings/{base,development,test,production}.cr` read the variables from ADR-0016;
      `DATABASE_URL` via `db.from_url`, `DATABASE_PASSWORD` merged in; `src/db/dialect.cr` with a
      comment pointing to ADR-0005
- [x] Root `compose.yml` (development only, ADR-0024): PostgreSQL 18 on port 5434 with databases
      `hedgerow`, `hedgerow_test`, `hedgerow_e2e`
- [x] `src/db/dialect.cr` sets `auto_vacuum = INCREMENTAL` on a new SQLite database before the first
      migration (ADR-0025); boot check for SQLite ≥ 3.37 (ADR-0005)
- [x] `/health` handler and route
- [x] Assets: design system CSS copied to `src/assets/css/` with cascade layers and the `app-` prefix
      (ADR-0002), empty `reader.css`; illustrations copied; fonts in `src/assets/fonts/` with
      `OFL.txt` each and a `README.md` naming source, version and the `pyftsubset` command used
      (ADR-0015); `@font-face` in `tokens.css`
- [x] Importmap with vendored Turbo 8 and Stimulus 3 (exact versions in
      `src/assets/js/vendor/README.md`); no theme script (ADR-0013)
- [x] Lucide icons via the `marten-lucide` shard (`treagod/marten-lucide`, ADR-0015): dependency in
      `shard.yml`, app registered and icon version pinned in `config/settings/base.cr` (1.37.0)
- [x] `src/locales/en.yml`, `de.yml`; `layouts/base.html` (html, head, `data-theme`, nonce on the
      importmap) and `layouts/auth.html`; a `/sign-in` page that renders the auth layout (the form
      comes in 1.1)
- [x] `bin/setup` (shards, `lucide sync`, `tmp/`, migrate), `bin/dev`, `bin/test-all`,
      `bin/e2e-server`, `bin/fixture-server`, `bin/smoke-container`
- [x] Fixture server and `SafeHTTP.allow_loopback_for_specs!` stub (the guard itself is 1.2)
- [x] Playwright: `package.json` (pinned `@playwright/test`, `@axe-core/playwright`),
      `playwright.config.ts` with the projects above, `e2e/support/`, `e2e/global-setup.ts`
      (sign-ups are added in 1.1)
- [x] `Containerfile` (ADR-0016): build stage `crystallang/crystal:1.21.0-alpine`, static binaries
      `bin/server` and `bin/manage`, `XDG_CACHE_HOME=/app/cache` in both stages so `lucide sync`
      writes to `/app/cache`, `collectassets`; runtime stage Alpine with `ca-certificates` and
      `tzdata`, user `hedgerow` (uid 10001), volume `/app/data`, port 8000
- [x] `.gitignore`; `LICENSE` (AGPL-3.0-or-later, ADR-0019); `THIRD_PARTY_NOTICES.md` listing
      every dependency with its license as ADR-0019 sets out: every shard in `shard.lock`, Turbo
      and Stimulus, the fonts, the Lucide icons; the image copies both to `/app/`

> **Prompt:** Implement Phase 1.0 of docs/PLAN.md. Read AGENTS.md, docs/ARCHITECTURE.md and
> ADR-0002, 0005, 0013, 0014, 0015, 0016, 0019, 0020, 0024 and 0025 first. Start with the Marten project and
> both databases, then `/health`, then assets and layouts, then the test tooling, the container
> last. The design system in docs/design-system/ is the visual reference; copy its CSS, do not
> rewrite it. Done when `bin/test-all` and `bin/smoke-container` pass; tick the boxes, write the
> gate record, report what blocked you. Do not commit.

### Phase 1.1: Accounts and web security

Read first: ADR-0004, 0013, 0014, 0017, 0023, 0024, 0026, 0029.

Gate: `bin/test-all`.
- `spec/apps/accounts/registration_spec.cr`: every `HEDGEROW_REGISTRATION` mode with and without an
  admin; without an admin (an empty database) `/sign-up` is closed in every mode and both pages
  show "This instance is not set up yet" with the `create_admin` hint; no account becomes admin by
  being first; `bin/manage create_admin` (prompt
  and `--password-stdin`) creates an admin; invitation valid, expired, used, revoked, missing; the
  stored token is a SHA-256 digest, never the token; passwords under 12 characters or over 72
  bytes are refused with a message (sign-up, change, `set_password`, `create_admin`), a 72-byte
  password with umlauts is accepted.
- `spec/apps/accounts/sessions_spec.cr` (ADR-0023): sign in and out; the session key rotates at
  sign-in and its row is deleted at sign-out; cookie `HttpOnly`, `SameSite=Lax`, no `Secure` in
  test; an expired row is ignored; the sliding expiry writes at most once a day; changing the
  password ends the user's other sessions (two clients); the cookie value appears nowhere in the
  `sessions` table; wrong password and unknown e-mail give the same message; `bin/manage
  set_password` ends all sessions.
- `spec/apps/accounts/https_spec.cr` (ADR-0024, production settings switched on in the spec): a
  plain-HTTP request answers 403 with the fix page, `/health` does not; `X-Forwarded-Proto: https`
  from a trusted proxy makes cookies `Secure` and adds HSTS; the same header from an untrusted peer
  is ignored; `HEDGEROW_INSECURE_HTTP=true` drops `Secure`, HSTS and the 403 and logs the warning.
- `spec/apps/accounts/settings_spec.cr`: theme `light`/`dark` renders `data-theme`, `system` omits
  it and renders both `theme-color` metas; a signed-in response sets the `hedgerow_theme` cookie and
  the signed-out sign-in page renders `data-theme` from it (ADR-0013); locale `de` renders German;
  `Accept-Language: de` with no stored locale renders German; the time-zone select stores a valid
  IANA name and refuses an unknown one (ADR-0026).
- `spec/apps/accounts/delete_account_spec.cr` (ADR-0029): a wrong password deletes nothing; the
  right one deletes the user and their sessions, signs out and sends
  `Clear-Site-Data: "cache", "storage"`; the last admin is refused; the admin
  "delete user" uses the same code. Phase 1.3 extends it to the feed tables.
- `spec/apps/accounts/admin_spec.cr`: non-admins get 404 on `/admin/*`; the last admin cannot be
  demoted or deleted; invitations create and revoke.
- `spec/hedgerow/i18n_spec.cr` extended: the key pairing still passes with the Marten and
  marten-auth keys in `de.yml` (exempt, each exists in the framework's English catalogue); every
  form submitted with invalid input under `de` shows no error message equal to the English one
  (ADR-0014).
- `spec/security/`: `csrf_spec.cr` (every unsafe route without a token answers 403),
  `throttle_spec.cr` (both sign-in keys, sign-up, password, delete account; per user and per
  address), `client_ip_spec.cr` (every case listed in ADR-0017: direct client, one and two trusted
  proxies, a spoofed header, an untrusted private peer, garbage, every entry trusted, empty
  trusted list),
  `headers_spec.cr` (the exact CSP string from ADR-0017, the nonce equals the importmap script's
  and the `csp-nonce` meta's, the other headers), `templates_spec.cr` (no `style=`, no `on…=`
  attribute and no `<script>` without `src` or the nonce, in template files and in rendered
  pages), `body_size_spec.cr` (2 MB).
- `e2e/accounts.spec.ts`: the admin (created by `bin/e2e-server`) creates an invitation, a second
  browser context signs up with the link; sign out; theme change persists over reload and the
  sign-in page keeps it after sign-out; German locale; `no-js-*` projects sign up and sign in; axe
  and screenshots of sign-in, sign-up, settings, admin users, admin invitations.

Gate passed (2026-11-20): `bin/test-all` — SQLite 100 examples (1 min 6 s), PostgreSQL 100 examples (1 min 7 s), Playwright 110 passed (90 SQLite full matrix in 1.2 min + 20 PostgreSQL subset in 21 s), 0 failed, 4 min 22 s in all; `bin/smoke-container` — passed (3 min 24 s with the image build, 10 s from cached layers), image 91.1 MB, `uid 10001`, runs with `HEDGEROW_INSECURE_HTTP=true`, `create_admin` via `podman exec -i … --password-stdin` turns the "not set up" page into the sign-in form, the plain-HTTP warning is logged, `zone.tab` present.

The reviewer reran the gate on 2026-11-20. `podman compose up -d` passed in 0.31 s.
`bin/test-all` passed in 4 min 46.01 s with 107 Crystal examples on SQLite (1 min 10 s)
and 107 on PostgreSQL (1 min 12 s). Playwright passed all 90 SQLite tests (41.8 s) and all
20 PostgreSQL tests (11.6 s). `bin/smoke-container` passed in 5 min 0.97 s with a fresh release
build. The container ran read-only as uid 10001, served its assets, accepted the first admin and
logged the plain-HTTP warning. A separate check with default HTTPS settings confirmed `/health`
returned 200 and `/sign-in` returned the 403 setup page.

Notes for later phases:
- German uses the informal "du" everywhere (owner, 2026-11-20). Marten ships its own `de.yml` with "Sie"; the `marten.schema.field.*` and `marten.db.field.*` keys our forms can raise are copied into `src/locales/de.yml` and rewritten with "du". Copy any further framework key the same way. marten-auth ships no messages.
- Passwords go through `Accounts::Password`, never `Crypto::Bcrypt::Password.create/verify`: the stdlib String API counts the terminating NUL and refuses 72-byte passwords. Hashes are identical to the stdlib's for up to 71 bytes (`registration_spec.cr`).
- Rate limits: `Hedgerow::Throttle` evaluates every matching `marten_throttle` rule (its own middleware stops at the first). The shard weights the previous bucket to approximate a rolling window. Add later rules (ADR-0017: `/feeds/new`, `/opml/import`, full text, `/img/*`) with `rule …` in `config/settings/base.cr`. The e2e server (`HEDGEROW_E2E=1`) switches throttling off.
- Sign-in and sign-up redirect to `/settings`, and "Back to reading" in `layouts/page.html` links to `/`. Phase 1.4 changes both to the reading view. Sign-out's `Clear-Site-Data` is Phase 3.2 (ADR-0021); account deletion already sends it.
- Middleware order (`config/settings/base.cr`) matters: `Accounts::ClientIP::Middleware` first (Marten memoizes the scheme from `X-Forwarded-Proto`), `Hedgerow::SecurityHeaders` before the session; production inserts `AssetServing` right after `SecurityHeaders`. Public routes are listed in `Accounts::RequireSignIn::PUBLIC`.
- Specs: `Browser` (`spec/support/browser.cr`) keeps cookies across requests, connects from a fixed peer (`X-Spec-Peer`), runs Marten's error handler like the server does, and has `sign_in_as(user)`. `SpecAccounts.create_user` reuses one bcrypt hash. Specs that change a user's password or sign out must use their own users; so must Playwright tests (`freshEmail`), because the shared theme users' storage states must stay valid.
- Playwright uses an optimized server binary at `tmp/e2e-server` with `MARTEN_ENV=test`. Concurrent bcrypt work in the debug binary stalled unrelated requests and caused browser timeouts.
- Security headers are sent in every environment, including on Marten's error responses. The server uses Marten's method/path logger in development as well as production so passwords and invitation tokens stay out of request logs.
- Marten's CSRF header is `X-CSRF-Token`; the Stage 3 `fetch` calls send it (ADR-0017 and 0021 corrected 2026-11-20).

- [x] `Accounts::User < MartenAuth::User` with `admin`, `theme`, `locale`, `time_zone`; e-mail
      lower-cased and unique; `Accounts::Invitation`
- [x] `Accounts::SessionStore` and the `sessions` table (ADR-0023)
- [x] `bin/manage create_admin <email>` (no echo, `--password-stdin`); sign-up (modes, closed
      without an admin, `?invite=`), sign-in, sign-out (`POST`); password rules; failed sign-in
      compares against a dummy hash
- [x] `Accounts::RequireSignIn` and an admin check; `Accounts::ClientIP.resolve(peer,
      forwarded_for, trusted)` and `request.client_ip_address` exactly as ADR-0017 says: trust
      `X-Forwarded-For` and `X-Forwarded-Proto` only when the socket peer is in
      `HEDGEROW_TRUSTED_PROXIES`, take the right-most entry that is not a trusted proxy; on an
      unparsable entry or when every entry is trusted, the socket peer; a private or loopback peer
      is not trusted for that reason, and the left-most entry is never a fallback
- [x] HTTPS rules from ADR-0024 (`Secure` cookies, HSTS, the 403 page, `HEDGEROW_INSECURE_HTTP`
      with its start-up warning; development and test always plain HTTP)
- [x] `/settings` with theme, locale, time zone and password forms and the "Delete account"
      section (`layouts/page.html`: one column, header with wordmark and "Back to reading");
      `Accounts::LocaleMiddleware`; the `hedgerow_theme` cookie for signed-out pages
- [x] `Accounts::DeleteUser` for self-deletion and the admin's "delete user" (ADR-0029); the
      self-deletion response sends `Clear-Site-Data: "cache", "storage"` (ADR-0021)
- [x] German translations of Marten's and marten-auth's validation messages in `de.yml` (ADR-0014)
- [x] `/admin/users`, `/admin/invitations`
- [x] `bin/manage set_password <email>` (no echo, ends all sessions)
- [x] `Hedgerow::SecurityHeaders` middleware (nonce in `script-src`, `style-src` and the
      `csp-nonce` meta); `request_max_body_size`; throttle rules for `/sign-in`, `/sign-up`,
      `/settings/password`, `/settings/delete-account`; request logging per ADR-0017
- [x] `e2e/global-setup.ts` signs in the admin created by `bin/e2e-server` and signs up the
      three theme users; `e2e/pages.spec.ts`
      page walk started

> **Prompt:** Implement Phase 1.1 of docs/PLAN.md. Read AGENTS.md, docs/ARCHITECTURE.md and
> ADR-0004, 0013, 0014, 0017, 0023, 0024, 0026 and 0029 first. Build the user model, `create_admin`
> and registration first, then sessions, then settings and admin pages, then the security and
> HTTPS middleware and their specs. Settings and admin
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
  - the deadline covers the whole call: a chain of slow redirects stops at the deadline, and two
    calls given one shared deadline stop together (ADR-0009);
  - `HEDGEROW_ALLOWED_PRIVATE_NETWORKS`: a listed CIDR and a listed host name pass; an unlisted
    private address fails; loopback, link-local, `169.254.169.254`, `fd00:ec2::254` and
    `100.100.100.200` fail even when listed;
  - the result has the final URL and the redirect chain; the User-Agent matches ADR-0008;
  - an ISO-8859-1 body is converted; a UTF-8 body with umlauts and emoji comes back byte-identical
    (the spike's bug).
- `spec/hedgerow/no_http_client_spec.cr`: no file in `src/` except `safe_http.cr` mentions
  `HTTP::Client`.
- `spec/apps/fetching/feed_parser_spec.cr`: RSS 2.0, RSS 1.0, Atom, JSON Feed 1.0 and 1.1 fixtures
  give the same struct, language included; guid fallbacks and the `sha256:` form of a guid over
  512 characters (ADR-0006); relative URLs against the entry URL, then the site URL, then the feed
  URL; only the 200 newest items are returned; dates in RFC 822 (with named and
  numeric zones), RFC 3339 and missing; image from `media:thumbnail`, `media:content`, enclosure,
  not the content's first `<img>` (corrected 2026-11-30, ADR-0008); an external entity and a billion-laughs document do not expand; HTML is "not a
  feed".
- `spec/apps/fetching/discovery_spec.cr`: each step of ADR-0008's order; it stops at the first step
  that confirms a feed; at most 5 candidates per step; the `www.` retry; a slow fixture makes the
  whole discovery stop at its one 10 s deadline with "No feed found in time".
- `spec/apps/fetching/sanitizer_spec.cr`: the XSS corpus in `spec/fixtures/xss/` (one file per case:
  at least `<script>`, `<img onerror>`, `javascript:` with tabs, newlines and entities in the scheme,
  `data:` URLs, `<svg><script>`, MathML, `<style>`, `<meta http-equiv=refresh>`, `<form>`,
  `<iframe srcdoc>`, `<base>`, `<object>`, unclosed and nested tags, `style=` attributes, `srcset`)
  plus mutation-XSS cases that libxml2 and HTML5 parse differently (`noscript`, `textarea`, `title`,
  comment tricks) leaves none of the forbidden elements, attributes or schemes after the lexbor
  pass; the output survives pass 3 (re-parse gives the identical string), and content that does
  not is refused; allowed markup survives; `h1` becomes `h2`; links get `rel` and `target`; images
  keep their original absolute URL with `loading` and `decoding`; 1×1 images are removed; card
  summary is plain text, 300 characters; sanitizing sanitized output changes nothing.
- `spec/apps/reader/image_url_spec.cr`: `Reader::ImageURL.rewrite` turns every `img src` into a
  signed `/img/` URL at render time; stored HTML contains no `/img/` URL; a different secret key
  gives working URLs for the same stored HTML.
- `spec/apps/reader/image_proxy_spec.cr`: signed-in plus valid signature returns the fixture image
  with the headers from ADR-0011; bad signature, signed-out, non-image content type and an SSRF
  target each answer 404; the SVG response carries the sandbox CSP; the `/img/*` throttle.

Gate passed (2026-11-23, after the review fixes): `bin/test-all` — SQLite 291 examples (1 min 27 s), PostgreSQL 291 examples (1 min 29 s), Playwright 110 passed (90 SQLite + 20 PostgreSQL), 0 failed; `bin/smoke-container` — passed (3 min 39 s with the image build), image 99 MB, the static binary links libxml2 and lexbor on Alpine.

Review fixes (2026-11-23): control characters and bad ports in URLs are `bad-url` and the request line is percent-encoded; local-use NAT64 (`64:ff9b:1::/48`) is always blocked; malformed redirect targets stay inside `SafeHTTP::Error`; the transport's own headers win over the caller's; a UTF-8 BOM survives `Result#text`; discovery tries all well-known paths; the guid fallback uses the resolved URL; `&#13;` no longer gets content refused; dimensions are read as HTML reads them; video, embed and object embeds from known hosts become links; specs now cover the fetch path for the allowlist, compressed bodies, pass 3 through `clean`, the default discovery deadline and every file under `src/`. Image streaming stays buffered (owner's decision).

Notes for later phases:
- `SafeHTTP.get` returns every HTTP status as a `Result` (final `url`, `redirects` with their statuses, `body`, `#text` decoded to UTF-8). Transport failures raise `SafeHTTP::Error` with `kind` one of `blocked`, `dns`, `connect`, `tls`, `timeout`, `too-large`, `redirects`, `bad-url`, `protocol`; Phase 1.3 can store it as `last_error`. It writes the request and reads the response itself rather than going through `HTTP::Client`'s request loop, whose retry swallowed errors raised while reading the body and tried to reconnect by name.
- `FeedParser.parse(text, feed_url)` takes `Result#text` and `Result#url`. `content_html` and `summary` are raw HTML from the feed; Ingest runs `Sanitizer.clean(content_html, entry.base_url)` and stores `nil` when it raises `Sanitizer::Refused`. `published_at` is nil when the feed has no readable date and may lie in the future; the first-sight and future-date rules are Ingest's. Entries come newest first (undated count as newest), at most 200.
- `Discovery.find` raises `Discovery::Error`; its `message` is already translated (`fetching.discovery.not_found` / `.timeout`), `key` names it. Input normalization (ADR-0027) is not in it.
- Discovery caps the steps read from the page (`<link rel=alternate>`, `<a href>`) at 5 candidates each and tries all 7 well-known paths in order. This is the owner's reading (2026-11-23); ADR-0008 is corrected accordingly.
- `Reader::ImageURL.rewrite(html)` is for the reader partial (1.4); thumbnails use `ImageURL.sign(entry.image_url)`. The proxy buffers the image (at most 10 MB) instead of streaming it; the owner kept this after the review (2026-11-23) until memory is a measured problem, and ADR-0011 is corrected accordingly (`ponytail:` comment in the handler). Every failure stays a 404 that way. `SecurityHeaders.apply` leaves a response's own `Content-Security-Policy` alone.
- Fixture server routes so far: `/redirect/<code>?to=`, `/slow?ms=[&to=]`, `/big?bytes=`, `/gzip?bytes=`, `/echo[/…]` (request headers as JSON, the raw request target in `X-Request-Target`) and `?content_type=` on any file; `requests` lists the paths in arrival order. Phase 1.3 adds `/status`, `/etag`, `/retry-after`. No spec covers TLS (there is no TLS fixture server); a manual check against a public host verified the certificate name.
- Spec seams, all reset in `spec_helper`: `SafeHTTP.resolver` (no DNS), `SafeHTTP.dialer` (see which checked address was dialed without reaching it), `SafeHTTP.allow_loopback_for_specs!` and `Sanitizer.after_pass2_for_specs!` (the last two raise outside the test environment).
- `SafeHTTP` refuses control characters and bad ports as `bad-url`, percent-encodes spaces and non-ASCII in the request line, and keeps its own `Host`, `User-Agent`, `Accept-Encoding` and `Connection` over the caller's. `Result#text` keeps a UTF-8 BOM; `FeedParser` drops it. A guid without an id falls back to the resolved entry URL. The sanitizer turns a CR from `&#13;` (WordPress writes it) into LF, reads `width="1px"` as 1, and links video, embed and object embeds from known hosts like frames.
- libxml2 is 2.9.13 on macOS and 2.13.9 in the Alpine build image, so sanitize's pass 1 can differ between them; a spec runs the corpus through the lexbor pass alone to show that pass holds by itself.

- [x] `Fetching::SafeHTTP` (per-call options `deadline`, `https_only`, `allow_private`,
      `max_redirects`, `max_bytes`; `HEDGEROW_ALLOWED_PRIVATE_NETWORKS`; resolver hook;
      `allow_loopback_for_specs!`)
- [x] `Fetching::FeedParser` and its fixtures in `spec/fixtures/feeds/` (synthetic)
- [x] `Fetching::Discovery`
- [x] `Fetching::Sanitizer.clean` (three passes, ADR-0010) and `Fetching::Sanitizer.summary`; XSS
      corpus
- [x] `Reader::ImageURL` (sign, verify, `rewrite` at render time; key from
      `HMAC-SHA256(secret, "hedgerow/image-proxy/v1")`) and `Reader::ImageProxyHandler` at
      `/img/<sig>/<b64>` (10 s deadline); throttle rule

> **Prompt:** Implement Phase 1.2 of docs/PLAN.md. Read AGENTS.md and ADR-0008, 0009, 0010 and
> 0011 first. Write the SSRF specs before SafeHTTP and the XSS corpus before the sanitizer; both
> are security boundaries, so do not loosen a spec to make it pass. Use only the standard library,
> lexbor and the pinned sanitize shard. No feed models yet. Done when `bin/test-all` passes; tick
> boxes, write the gate record, report blockers. Do not commit.

### Phase 1.3: Feeds, subscriptions and the worker

Read first: ADR-0005, 0006, 0007, 0008, 0017 (OPML limits), 0018, 0025, 0027, 0029,
`docs/ARCHITECTURE.md` "Data model".

Gate: `bin/test-all`. This phase adds forms but no reading UI; its browser tests come in 1.5.
- `spec/apps/feeds/models_spec.cr`: migrations create the tables and indexes from
  `docs/ARCHITECTURE.md` on both databases; unique constraints hold; ids are never reused after a
  delete, on every table of ADR-0018 (insert two, delete the newer, insert: the id is larger).
- `spec/apps/feeds/feed_url_spec.cr` (ADR-0027): `HTTP://Example.COM:80/feed/#x` and
  `https://example.com/feed` give one `url_key`; IDN hosts become punycode; path and query keep
  their case.
- `spec/apps/feeds/ingest_spec.cr`: a new entry creates one `user_entries` row per subscriber; the
  same guid with new content updates the entry and leaves read and star state alone; every
  `user_entries.feed_id` and `published_at` equals its entry's; missing dates and future dates use
  first sight; a changed date in the feed leaves `published_at` alone; a guid over 512 characters
  is stored as `sha256:<hex>`; content is sanitized; the 201st item of a document is not stored;
  `last_seen_at` and `feeds.last_parsed_at` are set; a subscription title equal to the first
  fetched feed title is cleared.
- `spec/apps/feeds/subscribe_spec.cr`: subscribing by site URL and by feed URL; two users
  subscribing to one URL in two spellings share one feed row and cause one fetch (fixture server
  count); two concurrent subscribes to one new URL end with one feed row (`ON CONFLICT`, ADR-0005);
  no transaction is open while the fetch runs; a new subscription gets rows for the 50 newest
  entries, the newest 10 unread; unsubscribing keeps starred rows and marks them read (that they
  show "Unsubscribed" is 1.4's `lists_spec`); resubscribing keeps those rows' state; subscribing to a gone feed fetches it and
  reactivates it, or shows "This feed is gone" and creates nothing; the subscription limit holds;
  error messages for not-a-feed, unreachable and blocked addresses (one generic text for every
  blocked address).
- `spec/apps/fetching/worker_spec.cr`: two claims on one feed, exactly one succeeds; an expired lock
  can be claimed; a second worker that selected a feed and claims it only after the first finished
  gets 0 rows (the feed is no longer due); an inactive feed cannot be claimed; a new feed being
  fetched inside the subscribe request is not claimed by a worker tick; every row of ADR-0008's
  back-off table via fixture routes; `If-None-Match` sent and 304 handled; 301 and 308 move
  `feeds.url`, 302 and 307 do not, a move onto an existing feed's URL does not; 410 deactivates
  and "Try again" reactivates; the lock is set right before each fetch, not for a whole batch;
  never two requests to one host at a time; `HEDGEROW_WORKER=external` starts no loop in the web
  process.
- `spec/apps/maintenance/cleanup_spec.cr` (ADR-0025): read rows older than 60 days and unread rows
  older than 180 days (timestamps moved back) are deleted, starred rows never; the variables change
  the periods; an unreferenced entry still in the feed is kept and the next fetch inserts nothing;
  one that left the feed is deleted; an unused feed goes, a used one stays; expired sessions and
  invitations go; deletes run in batches; `incremental_vacuum` runs on SQLite; `bin/manage vacuum`.
- `spec/apps/feeds/opml_spec.cr`: import with folders; 2,001 outlines and 4 nesting levels are
  refused with a message; an external entity does not expand; duplicates and invalid URLs are
  counted as skipped, and so are outlines over the subscription limit; with 199 folders, an import
  with three folders creates one, imports the other two folders' feeds without a folder and lists
  those two folders as skipped (ADR-0027);; a new feed gets its title
  from `title`, `text` or the host (ADR-0027); export then import into a new user gives the same
  subscriptions, folders and titles.
- `spec/apps/accounts/delete_account_spec.cr` extended: after deletion no row with the user's id
  exists in any table.
- `spec/apps/feeds/handlers_spec.cr`: add, edit (title, folder), refresh, unsubscribe, folder
  create, rename and delete, the 201st folder refused, OPML import and export; another user's subscription or folder id
  answers 404; throttle rules for `/feeds/new` and `/opml/import`.
- `spec/apps/feeds/resanitize_spec.cr`: `bin/manage resanitize` rewrites stored content.

Gate passed (2026-11-23): `bin/test-all` — SQLite 367 examples (2 min 1 s), PostgreSQL 367 examples (2 min 15 s), Playwright 165 passed (135 SQLite + 30 PostgreSQL), 0 failed; `bin/smoke-container` — passed, image 114 MB.

Gate passed again after the review fixes (2026-11-23): `bin/test-all` — SQLite 402 examples (2 min 7 s), PostgreSQL 402 examples (1 min 51 s), Playwright 165 passed (135 SQLite + 30 PostgreSQL), 0 failed; `bin/smoke-container` — passed, image 114 MB. What two reviews found and what changed:
- One writer per feed and per user: `Feeds::Queries.lock_feed` / `lock_user` (a portable `UPDATE … SET updated_at = updated_at`) open every transaction that adds or removes a feed's rows: `Ingest.write`, `Subscribe.add_subscription`, `Unsubscribe`, each OPML chunk. Order: the user's row, then feed rows by `url_key`. On PostgreSQL READ COMMITTED a fan-out and a backfill (or an unsubscribe) no longer miss each other's rows.
- The subscription limit and the 200-folder limit are checked again under the user's lock (`Subscribe.reserve`, per OPML chunk, `Folder.find_or_create`); two requests at once can no longer pass them.
- The worker's claim returns a lease (`locked_until` in whole milliseconds) and re-checks for a subscriber; the result is written only while the lease holds (`Ingest::LeaseLost`). Only 200 (and 304) count as success. A permanent redirect that keeps the `url_key` (http → https, a trailing slash) updates `url`; the move is its own statement after the outcome is stored. `Worker#stop` ends the loop on SIGTERM (server and `bin/manage worker`).
- Subscribe keeps ETag and Last-Modified of its first fetch and stores the requested URL after a 302/307; a gone feed is claimed only while it is still gone, and the answer reads the feed again.
- Cleanup deletes each batch with its filters again (a row starred or a session renewed meanwhile stays) and walks unused feeds and unreferenced entries by id until none are left.
- OPML: the file is decoded first (UTF-16 by its BOM, else the declared encoding), then any DTD is refused, in the text and again in the parsed document; every outline is walked and counted, below feed outlines too; an empty `xmlUrl` counts as skipped; every folder outline is created, empty ones too. `FeedURL` refuses ports above 65535.
- The content hash includes the entry's base URL; new entries go in with one `bulk_create`; `resanitize` writes only content it read (`each_batch`, conditional update).
- Race specs force the interleaving with `Hedgerow::Checkpoint` (a no-op outside specs) and `SpecInterleave.run`; each one was seen failing on the code before the fix (the feed-writer ones on PostgreSQL only, SQLite serializes writes).

Gate passed after the owner's code review (2026-11-25), which moved routes into included maps and handlers onto Marten's generic handlers, one per file (see the notes below): `bin/test-all` — SQLite 402 examples (2 min 11 s), PostgreSQL 402 examples (1 min 57 s), Playwright 165 passed (135 SQLite + 30 PostgreSQL), 0 failed; `bin/smoke-container` — passed, image 113 MB.

Deviations and readings (ADR-0007, 0008, 0014 and 0027 corrected to match on 2026-11-24):
- Back-off: `min(base × 2^failure_count, 24 h)` uses the count after the failure, so the first failure waits 2 × base; the jitter (0–10 %) is added after the cap, so a long-failing feed waits 24–26.4 h. The `Retry-After` row is capped at exactly 24 h.
- `FeedURL.normalize` percent-encodes bytes outside printable ASCII in path and query (case and order kept), so every `url_key` is ASCII.
- OPML import never fetches (ADR-0007). A gone feed in the file gets the subscription and the treatment of "Try again": active, failures 0, due now; if it is still gone, the worker deactivates it again and the subscription stays (owner's decision, 2026-11-23).
- An OPML outline's name is kept as the subscription's title unless the feed has been parsed and its title is that name. A never-parsed feed's title is only a placeholder from some outline, so comparing with it would lose the name on a fresh instance; the first parse clears names equal to the publisher's title, as ADR-0027 says. Approved with the review-fix plan.
- OPML with any `<!DOCTYPE` is refused, not only one with `<!ENTITY`.
- A parsable feed with a 2xx other than 200 (e.g. 206) is a failure `http-<code>`, in the worker and in discovery: ADR-0008's table names only 200 and 304 as success.
- One request per host holds within one worker process, across ticks too (a tick waits for its fetches). Two worker processes, or two web processes during a deploy, can each fetch from one host, and a redirect can reach a host another fetch is using; README says so (owner's decision, 2026-11-23: document, no host lease).
- Throughput stays as ADR-0007 sets it, 20 feeds per 10 s, about 3,600 feeds at the 30-minute interval; README says so and "Fetch now" no longer promises a minute (owner's decision, 2026-11-23).
- `bin/manage worker`, `vacuum` and `resanitize` print plain English: CLI output is for the operator, not ADR-0014's user-visible UI (owner's decision, 2026-11-23; the `create_admin` prompts from 1.1 stay translated).
- `Discovery::Error` gained `kind`, the `SafeHTTP::Error` kind of the URL's own request, so Subscribe can tell blocked and unreachable from "no feed"; key and message are unchanged.
- "Unsubscribed" on kept starred rows: the rows (read, starred, `feed_id` kept, no subscription) are proven in `subscribe_spec`; the label is in 1.4's gate (`lists_spec`), and the 1.3 gate text above says so.

Notes for later phases:
- Routes: `/feeds/new` redirects to `/feeds/<subscription id>` and `/folders/new` to `/folders/<folder id>`; both pages are 1.4's (`<id:pk>` is the subscription's or folder's id, looked up through `user.subscriptions` / `user.folders`, 404 otherwise). Unsubscribe and folder delete redirect to `/`.
- Routes live in a map per path prefix in the app's `routes.cr` (`Feeds::FEED_ROUTES`, `FOLDER_ROUTES`, `OPML_ROUTES`, `Accounts::SETTINGS_ROUTES`, `ADMIN_ROUTES`), included in `config/routes.cr` under a namespace: names are `feeds:edit`, `settings:theme`, `admin:users`. 1.4's `/feeds/<id>` and `/folders/<id>` join those maps (`feeds:show`, `folders:show`); `/entries` gets its own map. A `routes.cr` that uses `<id:pk>` requires `hedgerow/record_id_parameter` first: the maps are drawn when their file loads. `spec/security/csrf_spec.cr` walks the included maps.
- Handlers: one per file, on Marten's generic handlers. A record page uses `RecordUpdate` or `RecordDelete` with `model`, `queryset user.subscriptions…` and `lookup_param :id` (this Marten needs `model` next to `queryset`), so another user's id is a 404; any other action on a record is a plain `Marten::Handler` that looks it up through `user.…` and raises `NotFound`; forms use `Marten::Handlers::Schema`. `include Accounts::SignedIn` gives a typed `user` (sign-in itself is the `RequireSignIn` middleware, ADR-0004). The settings forms share the `Accounts::SettingsPage` concern, which renders the whole page and fills the forms not posted.
- Marten memoizes `user.subscriptions`, `user.folders` and `user.user_entries` per user object, result cache included: after `to_a` or `each` on the bare relation, `count` and `exists?` answer from that cache. Use `.all`, `filter` or `order` for a fresh query.
- Marten's `Model.transaction` returns a Bool, not the block's value. Templates cannot render a `record`; pass hashes or plain values.
- Read state only through `UserEntry#mark_read!`, `#mark_unread!`, `#star!`, `#unstar!` (each returns whether it changed something and touches `updated_at`) and `UserEntry.mark_all_read!(rows, up_to)` (`up_to` = the highest `user_entries.id` the list showed, ADR-0018). A kept starred row of an unsubscribed feed has `feed_id` but no `subscriptions` row: that is the "Unsubscribed" case. `Subscription#display_title` is the user's name or the feed's title.
- `feeds.last_error` holds a SafeHTTP kind, `not-a-feed`, `gone` or `http-<code>`; the texts are `feeds.errors.*` (`FeedEditHandler#error_text`). From 10 consecutive failures (`failure_count >= 10`) the sidebar should flag the feed (ADR-0008); 1.3 shows the last error and last success only on the edit page.
- The worker starts inline from `src/server.cr` unless `HEDGEROW_WORKER=external` (also in `bin/e2e-server`, where it fetches from the fixture server). It ticks every 10 s (20 due feeds, `HEDGEROW_FETCH_CONCURRENCY` hosts at once, one host per fiber), runs the cleanup 10 minutes after start and then daily, and logs as `hedgerow.worker` / `hedgerow.cleanup`. "Fetch now" and "Try again" only make the feed due; the next tick fetches it. Neither is throttled.
- Writes that can meet another process's SQLite write lock go through `Hedgerow::DB::Dialect.retry_busy { … }` around the whole transaction (Subscribe, Unsubscribe, Ingest from the worker, OPML chunks of 100 outlines, folder creation).
- A transaction that adds or removes a feed's `user_entries` starts with `Feeds::Queries.lock_feed`; one that adds subscriptions or folders starts with `lock_user` (via `Subscribe.reserve` for subscriptions). Lock order: user, then feeds by `url_key`. Marking read or starring needs neither.
- `Unsubscribe.call(user, subscription)`. Marten refuses `delete` on a relation set such as `user.subscriptions` ("Delete with joins"); filter by the signed-in user's id instead.
- The worker's `claim` returns a lease; `Worker.process(feed, lease, deadline)` writes only while it holds.
- New feeds from OPML are due at once and titled from the outline (`title`, `text`, host), and the outline's name is the subscription's title until the first parse clears it if the publisher uses it too.
- 1.4: the All and Today lists order by `published_at DESC, id DESC` over all of a user's rows; the review asked for an index `(user_id, published_at, id)`. Add it with those queries and check their plans on both databases (ARCHITECTURE "Data model").
- Spec helpers: `SpecFeeds.feed`, `.subscribe`, `.entry`, `.user_entry`, `.rss`/`.item` (synthetic RSS), `.with_fixtures`, `.concurrently` (fibers that really interleave). `SpecInterleave.run(:checkpoint, first, second)` stops `first` at a `Hedgerow::Checkpoint.reach(:checkpoint)` until `second` has run or waits on a lock (on SQLite that wait is the 5 s busy_timeout); `SpecInterleave.at(:checkpoint) { … }` runs a block there. Fixture server: `/status/<code>[?file=]`, `/retry-after?status=&seconds=` (seconds or an HTTP date), `/etag/<file>` (ETag and Last-Modified, 304 on `If-None-Match`), `/slash/<file>` (301 to the same path with a trailing slash), `headers_for(path)`, `max_concurrency_for_host`. Playwright: `e2e/support/feeds.ts` (`addFixtureFeed(page, path)` returns the subscription id, `addFolder`).

- [x] Models and migrations: `feeds`, `entries`, `folders`, `subscriptions`, `user_entries`
      (Stage 1 columns only); `AUTOINCREMENT` on SQLite, or stop and report (ADR-0005)
- [x] `Feeds::FeedURL.normalize` and `url_key` (ADR-0027)
- [x] `UserEntry#mark_read!`, `#mark_unread!`, `#star!`, `#unstar!` and `UserEntry.mark_all_read!`
      (they touch `updated_at`; ADR-0018)
- [x] `Feeds::Ingest` (200 items, `last_seen_at`), `Feeds::Subscribe` (fetch first with a 10 s
      deadline, then one short transaction; 50 newest; per-user limit); the 200-folder limit per
      user (ADR-0027), `Feeds::Unsubscribe`
- [x] `Fetching::Worker` (loop, claim right before each fetch, concurrency, per-host
      serialization, back-off, moves, 410 and reactivation), started inline by the server or by
      `bin/manage worker`
- [x] `Maintenance::Cleanup` (ADR-0025), run by the worker loop; `bin/manage vacuum`;
      `HEDGEROW_KEEP_READ_DAYS`, `HEDGEROW_KEEP_UNREAD_DAYS`
- [x] `Feeds::Opml` import and export; "Your data" on `/settings` links the export (ADR-0029)
- [x] Pages in `layouts/page.html`: `/feeds/new` (URL field; when discovery finds several feeds,
      a choice), `/feeds/<id>/edit` (title, folder, refresh, last error and last success, "This
      feed is gone" with "Try again", unsubscribe behind a confirmation `popover`), `/folders/new`, `/folders/<id>/edit`, `/opml` (import form,
      export link). After adding a feed the handler redirects to `/feeds/<id>`; that page arrives
      in 1.4, until then the spec checks only the `Location` header
- [x] `bin/manage resanitize`

> **Prompt:** Implement Phase 1.3 of docs/PLAN.md. Read AGENTS.md, docs/ARCHITECTURE.md and
> ADR-0005, 0006, 0007, 0008, 0017, 0018, 0025, 0027 and 0029 first. Order: models and migrations,
> URL normalization, `Feeds::Ingest`, subscribe and unsubscribe, the worker, the cleanup, OPML, then
> the forms. No network request inside a database transaction. Every query for user data starts
> from `request.user`. No raw SQL outside `queries.cr`, and only portable SQL there. Do not build
> lists or the reader. Done when `bin/test-all` passes; tick boxes, write the gate record, report
> blockers. Do not commit.

### Phase 1.4: App shell and opening articles

Read first: ADR-0002, 0003, 0013, 0015, 0026, `docs/design-system/README.md` and `demo.html` (v0.2).

Gate: `bin/test-all`.
- `spec/apps/reader/lists_spec.cr`: `/unread`, `/starred`, `/today`, `/all`, `/feeds/<id>`,
  `/folders/<id>` and `?show=all` return the right entries for the signed-in user only, newest
  first; `/` redirects to `/unread`; another user's feed or folder answers 404; `/today` follows
  the user's time zone (`Pacific/Auckland` and `America/Los_Angeles` at the same instant differ);
  "Unsubscribed" starred entries appear in Starred and All without a feed link.
- `spec/apps/reader/entry_spec.cr`: an entry URL renders the whole shell with the entry, the card
  has `aria-current="true"`, the shell has `data-mobile-view="reader"`; a plain `GET` marks it
  read; `Sec-Purpose: prefetch`, `X-Sec-Purpose: prefetch` and `X-Hedgerow-Precache: 1` do not;
  an entry the user has no row for answers 404, and so does an entry outside a feed or folder
  scope; after opening, `/unread/entries/<id>` still lists the (now read) entry, also when it sorts
  onto a later page (`current=`); the reader's previous and next links point to the neighbours in
  the scope's order and are absent at the ends.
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
    shows the matching artwork, both `<img>` are `loading="lazy"` for `system`, and the other file
    is not fetched;
  - axe and screenshots: `unread`, `entry`, `starred-empty`, `no-feeds`, `unread-empty`,
    `drawer-open` (tablet and phone).

Gate passed (2026-11-25, rerun on the final tree after the owner's UI changes, the review fixes and the owner's answers below, including the settings dialogs): `bin/test-all` — SQLite 428 examples (2 min 18 s), PostgreSQL 428 examples (2 min 2 s), Playwright 359 passed (296 SQLite + 63 PostgreSQL), 26 skipped (19 + 7: the drawer test at 1200 px and wider, the two dialog tests, OPML-close and session-expiry tests without JavaScript, the no-JavaScript form test with it), 0 failed, none flaky; `bin/smoke-container` — passed, image 114 MB. The run before the review fixes: 426 / 426 examples, 329 passed. First run: SQLite 419, PostgreSQL 419, Playwright 269 passed. The screenshots of every project were reviewed; what they showed and was fixed: the visually hidden "Unread" text of the cards stretched the document below the shell (`.app-app` is now `position: relative`), the drawer button, close button and phone back link showed on desktops (their show/hide rules moved to `@layer utilities`), the RSS `author` e-mail form in the fixture (now `dc:creator`).


Review (two Codex reviewers, 2026-11-25; reports in `tmp/reviews/`). Each fixed bug has a spec that failed on the code before the fix:
- Back restored Turbo's snapshot from before the open: stale unread dots and counts (both reviewers). `layouts/app.html` and `layouts/page.html` send `<meta name="turbo-cache-control" content="no-cache">`; without JavaScript the browser reused its stored copy the same way, so `Reader::ListPage` and `Feeds::SidebarPage` send `Cache-Control: no-store` (personal pages; the Stage 3 service worker caches through its own Cache API, ADR-0021). `shell.spec` opens an article and the next one, then goes Back twice without a reload (failed with 9 instead of 8 in `desktop-light` and `no-js-desktop`).
- An entry URL with a malformed `before=` marked the entry read before answering 400 (both): the cursor is parsed first (`entry_spec`).
- The cursor `published_at < t OR (published_at = t AND id < i)` gave both databases only `user_id` as the index bound, so later pages and neighbours walked the user's rows down to the cursor. It is now the row-value comparison `(published_at, id) < (t, i)` in `Reader::Queries` (raw SQL, so in a `queries.cr`); same order and rows. `lists_spec` checks every later page, next and previous of all eight lists (two-feed folder, tied timestamps) with `Dialect.seeks?`, and that the OR form fails it.
- The sidebar counts read every row of the user (SQLite: `user_entries_feed_idx (user_id=?)`): new index `user_entries_unread_feed_idx (user_id, read, feed_id)`, checked with `Dialect.index_only?` on both databases. `Feeds::Sidebar.build` groups the feeds by folder once instead of once per folder.
- Two requests opening the same unread row: the second kept `read = false` in memory and rendered the card unread; a successful change also reloaded the row and dropped its loaded entry and feed. `UserEntry#change` now sets the new state on the loaded row either way, keeps its relations, and stores `updated_at` in milliseconds so the loaded value equals the stored one (`models_spec`).
- A card click after the session ended showed Turbo's "Content missing": `list-state` handles `turbo:frame-missing` and shows the response as the page (`shell.spec`). A `turbo-visit-control` meta on the sign-in layout was tried first and dropped: it turned a wrong password's re-rendered form into a reload.
- Closing the dialog after an OPML import left "No feeds yet" on the page: the report is a `changed` target of the `modal` controller, which reloads the page when such a dialog closes (`shell.spec`).
- `/feeds/new`, `/folders/new` and `/opml` answer differently for the `modal` frame: `Vary: Turbo-Frame` (`handlers_spec`).
- The folder toggle was 30 px wide; the design system asks for 40 × 40 px targets (`shell.spec` measures it).
- Specs made stronger without a bug behind them: every list with several rows in an order that is neither insertion nor id order, a folder of two feeds, the 404 matrix over all six lists with real ids, `?show=all` and the `Turbo-Frame` header, a foreign `current=` and `/sidebar?path=`, the Unsubscribed reader from Starred and All; frame `GET` marks read, frame `GET` with a prefetch header and `HEAD` (405) do not, a repeat `GET` keeps `updated_at`; paging and neighbours over 32 equal timestamps across the page boundary; Today's start worked out by hand for five instants including both zones' DST changes (`spec/hedgerow/dates_spec.cr`), with `Scope.state(user, kind, now)` taking the day once per request; card times in English and German; hostile feed values from `Feeds::Ingest` to the page (escaped titles, author, feed and folder names; stored HTML clean; both proxied images decode to their originals; `lang`; the CSP on list, folder, reader and sidebar); column geometry instead of a visible count, `:popover-open`, the reader frame request with the page kept, the read card's computed style, the artwork after opening the drawer; Unread and an entry in the page walk (`unread-page`, `entry-page`); add feed, new folder and OPML import submitted as pages without JavaScript.

Questions for the owner, and the owner's answers (2026-11-25):
- After opening A and then B, the live list still shows A (dimmed) where a reload of B's URL does not. **Kept** (owner): reconciling the list on every open would move the cards, lose the scroll position and the pages loaded below. ADR-0003 is amended to say so, along with the other readings of this phase (prefetch, no-store, `/sidebar?path=`, the merged open row, the row-value cursor).
- An entry that sorts onto a later page is not current in the first page's list (Next from the 30th entry, or its deep link): ADR-0003 lists the scope's first page on an entry URL and lets the pagination frame carry `current=` (1.5). The neighbours themselves cross the page boundary (specced).
- With the System theme and JavaScript off, browsers ignore `loading="lazy"`, so both landscapes load. **Accepted** (owner): without JavaScript the second image (about 2 KB) is the price; ADR-0013 carries a dated correction.
- Collapsed folders open again when the sidebar frame reloads. **Accepted for now** (owner); a stored state is a Phase 1.5 box.
- `list-state`'s `turbo:frame-missing` page visit: ADR-0002's line for `list-state` **amended** (owner).
- Marten selects every column of `entries` for the cards, including `content_html`: Marten has no column deferral, only `pluck`; bounded at 30 rows. Worth revisiting when Stage 2 adds full text.
- An open costs the sidebar counts twice (the full page and the `/sidebar` reload), as ADR-0003 prescribes.
- Template hashes with more than 8 keys rendered empty (Marten's `Template::Value` had no `hash`). **Patched** (owner): `src/ext/marten_template_value_hash.cr` gives it the hash that agrees with its `==`; `spec/hedgerow/template_value_hash_spec.cr` (12 keys, failed before the patch). The upstream issue text is in `docs/upstream/marten-template-value-hash.md`, not filed yet.

Deviations and readings:
- Entry links never prefetch: `data-turbo-prefetch="false"` on the `article_list` and `article_reader` frames. Turbo 8.0.23 reuses a hover prefetch's response for the click, and that request carries `X-Sec-Purpose: prefetch`, so opening would never mark read. The three exemptions of ADR-0003 are implemented and specced (`entry_spec`); scope links still prefetch.
- The sidebar frame reloads from `/sidebar?path=<page>` (ADR-0003 wrote `src="/sidebar"`, now amended): the frame needs the page to mark the current list and to give the theme form its `next`.
- The theme form in the sidebar posts a hidden `next`; `ThemeHandler` follows it only for a local path (`/…`, not `//`, no backslash or control character), otherwise `/settings?saved=1` as before (`settings_spec`).
- The drawer is the `popover` attribute (ADR-0002) instead of demo.html's script (`data-drawer-open`): opened from the list header and the phone's "Feeds" tab, closed by its button, Escape, or any navigation.
- The sidebar flags a gone (inactive) feed too, not only one with 10 failures.
- No count next to the list title (demo.html shows one): it would go stale after a frame navigation; the sidebar has the counts.
- Links demo.html does not have, so the 1.3 pages are reachable: "New folder" in the sidebar, a settings icon on feed and folder lists (their edit pages), "Import OPML" in the no-feeds empty state.
- Folders are `<details>`, but the folder link is outside the `<summary>`: a summary must not contain a link (axe `nested-interactive`). The summary is a chevron toggle labelled "Feeds in <name>" over the left edge of the folder row.
- The list query has no `OR entry_id = ?`: the open row (or `current=`) is read by itself and merged into the page when it sorts onto it, so the list keeps its index. Rows and order are ADR-0003's "the scope's rows, or the open entry" (ARCHITECTURE updated).
- `before=` is parsed (400 when malformed) already, because `current=` is tested on a later page; the "Load more" link is 1.5.
- The "·" between card meta parts comes from CSS `::before`: the i18n spec counts literal characters in templates.
- `spec/hedgerow/i18n_spec.cr` strips tags with quoted attribute values intact; it cut Stimulus's `data-action="turbo:frame-load->list-state#frameLoaded"` at the `>`.
- The shared e2e theme users' feed pages use the new synthetic `spec/fixtures/feeds/shell.xml`; `atom.xml`'s thumbnails on `feeds.example` make the image proxy answer 404 (correctly), which `watchErrors` counts.
- Sign-in and sign-up land on `/unread`; `/` redirects there.

Notes for later phases:
- Template hashes and NamedTuples may have any number of keys through `src/ext/marten_template_value_hash.cr` (Marten's `Template::Value` has no `hash` of its own; delete the patch when it does). Empty strings and empty arrays are true in `{% if %}`: pass `nil` or a Bool.
- Routes: `/<scope:scope>` (`scopes:list`, `scopes:entry`) with the `scope` route parameter (`unread|starred|today|all`, `src/apps/reader/routes.cr`), `feeds:show` / `feeds:entry` and `folders:show` / `folders:entry` in the existing maps, `sidebar`, `root`. No `/entries` map yet: 1.5 creates it with its first `/entries/<id>/…` route.
- `Reader::ListPage` is the shell concern (`ScopeHandler` < `Template`, `FeedHandler` and `FolderHandler` < `RecordDetail`); it renders `layouts/app.html` with `scope`, `cards`, `empty`, `entry`, `sidebar`, `mobile_view` and `page_title`. `Reader::Scope` holds a list's rows: `rows`, `page_query(before)`, `page(before, extra)`, `next_query`, `previous_query`, `url`, `entry_url`; `Scope.key(row)` is the cursor `{published_at, user_entries.id}`.
- 1.5 pagination: the "Load more" frame must carry `current=` and `show=all` from the page it sits on; `ListPage#before` already parses `before=`.
- 1.5 star, mark unread and mark all read must refresh the card and the sidebar too: `list-state` reloads the sidebar frame (`/sidebar?path=`) only after an `article_reader` frame load.
- Shell pages are `Cache-Control: no-store` and have no Turbo snapshot (`turbo-cache-control: no-cache`): Back always renders from the server. `list-state` also handles `turbo:frame-missing` (a full page visit with the response), as ADR-0002 now says.
- Plan checks: `Hedgerow::DB::Dialect.plan`, `full_scan?`, `seeks?` (the cursor bounds the index range) and `index_only?`; PostgreSQL is asked with sequential and bitmap scans off. `SpecPlans.count_sql` gives a query set's `COUNT` SQL. A new cursor query goes through `Reader::Queries::OLDER`/`NEWER`.
- Redirect back to a page: reuse `ThemeHandler#local_path?` for any `next` parameter.
- Every new list query goes into `lists_spec`'s plan check: `Hedgerow::DB::Dialect.full_scan?(sql, args)` (SQLite `EXPLAIN QUERY PLAN`; PostgreSQL `EXPLAIN` with `enable_seqscan` off, which must show an `Index Cond` on `user_id`) and `SpecPlans.sql(query_set, limit)`.
- `checkA11y` waits for running animations first: axe measured the danger button in a dialog still fading in (3.99:1 against a half-transparent background; the settled colours pass).
- Dates only through `Hedgerow::Dates` (`card`, `absolute`, `start_of_today`); the user's zone is `Time::Location.load(user.time_zone!)`.
- Shell CSS: show/hide rules for shell controls live in `@layer utilities`, because `components` (`.icon-button`) sets `display` after `layout`.
- E2E: `openFresh(browser, testInfo, label)` is a fresh account with the project's theme (use it whenever a test changes read or star state), `openWith(browser, testInfo, storageState)` a second browser of the same user, `submitForm(page, formPage, action, form)` a form post with its CSRF token. `spec/fixtures/feeds/shell.xml` has 12 items, three thumbnails on the fixture server, newest first "The quiet rewards of getting outside".
- UI changes after the 1.4 gate (owner's feedback, 2026-11-25), already built: settings, admin and the feed and folder pages render in the shell (`layouts/page.html` with the sidebar, `Feeds::SidebarPage`); "Add a feed", "New folder" and "Import OPML" open in a `<dialog>` through the `modal` frame (`layouts/modal.html`, controller `modal`, ADR-0002 amended); the OPML page only imports, with a drop box (controller `dropzone`), and export moved to `/settings` "Your data"; the theme switch is three submit buttons (`aria-pressed`), no "Apply"; "Sign out" is in the sidebar; the phone's bottom navigation lists the four scopes instead of a "Feeds" button; the drawer slides in and out (CSS transitions, `@starting-style`); the sidebar's tagline sits above the landscape, which ends on the bottom edge. Second round (owner, after the review): the list header of a feed or folder has two icon links that open dialogs, settings (`settings`: rename and move, "Fetch now", which answers in the dialog) and unsubscribe or delete folder (`trash-2`, its own confirmation); without JavaScript they are pages (`/feeds/<id>/unsubscribe` and `/folders/<id>/delete` answer GET with the confirmation). Saving in the dialog ends on the list; on the page it stays with "Saved.". ADR-0002 amended.
- 1.5 focus after Turbo updates: include the dialog. `showModal()` focuses the first field and closing returns focus to the link, but after a successful dialog form the `modal` controller's page visit leaves the focus on `<body>`, and a 422 or the OPML report replaces the `<dialog>` (focus goes to its first control again).
- 1.5 `e2e/feeds.spec.ts`: add feed, the choice between discovered feeds and OPML import run in the dialog with JavaScript and on the pages without it (`no-js-*`); OPML export is the "Export OPML" button on `/settings`. `e2e/shell.spec.ts` already covers the dialog happy paths and Escape.
- 1.5 keyboard: the `?` help dialog can reuse `.app-modal`; Escape already closes the add-feed dialog, so the `keyboard` controller must ignore keys while a dialog is open. With the drawer's slide-in, no-JS Playwright clicks need `openDrawer(page)` (waits for the transition).

- [x] `layouts/app.html` from `demo.html` (prefix `app-`), three breakpoints, sidebar as `popover`
      below 1200 px, bottom navigation below 768 px
- [x] `feeds/_sidebar.html` (scopes with counts, folders as `<details>`, feeds with counts and the
      problem flag from 10 failures, add-feed and OPML links, settings link, theme form, landscape
      artwork light and dark) and the `/sidebar` route for frame reloads
- [x] `src/apps/feeds/queries.cr` for the sidebar counts
- [x] `reader/_list.html` (frame `article_list`, first 30 entries, filter chips "Unread" and "All"
      for feeds and folders), `reader/_card.html` (unread dot, title, feed, relative time,
      summary, optional thumbnail through `/img/` with `aspect-ratio` and lazy loading; no stock
      image when there is none)
- [x] `reader/_reader.html` (frame `article_reader`: title, feed, author, date, toolbar with the
      link to the original, previous and next links (ADR-0003), content with `lang`, images
      through `Reader::ImageURL.rewrite`; empty state). Star and mark-unread buttons come in 1.5
- [x] Empty states with `empty-feeds.svg`, `empty-inbox.svg`, `empty-saved.svg`
- [x] Routes and handlers from ADR-0003; mark read on open with the prefetch exemptions; the open
      entry stays in its list; 404 outside a feed or folder scope
- [x] Stimulus `list-state` controller (ADR-0003)
- [x] Date and relative-time helper with locale and the user's time zone (ADR-0014, 0026); "Today"
      in the user's zone

> **Prompt:** Implement Phase 1.4 of docs/PLAN.md. Read AGENTS.md, docs/ARCHITECTURE.md,
> ADR-0002, 0003, 0013, 0015 and 0026, and the design system's README and demo.html first. Build the
> layout from demo.html's markup, then the sidebar, list and reader as server-rendered pages that
> work without JavaScript, then add the Turbo frames and the `list-state` controller. No state is
> held only in the browser. Done when `bin/test-all` passes; tick boxes, write the gate record,
> report blockers. Do not commit.

### Phase 1.5: Reading actions, feed management in the browser, the full page matrix

Read first: ADR-0002, 0003, 0006, 0020, 0028.

Gate: `bin/test-all`. After it passes, `tmp/screenshots/` holds every page of `e2e/pages.spec.ts`
for every project.
- `spec/apps/reader/actions_spec.cr`: star, unstar, mark unread, mark read for one entry; mark all
  read for each scope marks only rows with `id <= up_to` (ADR-0028: an entry ingested after the page
  was rendered stays unread even when it is dated a week earlier; a missing or non-numeric `up_to`
  answers 400); each action on another user's entry answers 404; after a no-JS post the
  redirect goes back to the page the form came from (same-origin path only).
- `spec/apps/reader/pagination_spec.cr`: cursor `before=<unix seconds>,<id>` pages through 75
  entries with equal timestamps without gaps or repeats, on both databases; a malformed cursor
  answers 400.
- `e2e/reading.spec.ts`: star in the reader (`aria-pressed` flips, Starred count changes), mark
  unread (back to the list, card undimmed), mark all read with the confirmation popover, scroll
  loads the next page, "Load more" without JavaScript, the reader's next/previous links, keyboard
  `j`, `k` (following those links), `s`, `m`, `o` and the `?` help dialog, focus stays visible and in order after each Turbo update, the list keeps its
  scroll position after opening an entry.
- `e2e/feeds.spec.ts`: add a fixture feed by site URL, choose between two discovered feeds, rename,
  move to a folder, refresh, OPML import (fixture file) and export (download parses as OPML),
  unsubscribe through its dialog.
- `e2e/no-js.spec.ts` (`no-js-*` projects): sign in, add feed, open entry, star, mark unread, mark
  all read, sign out (ADR-0020).
- `e2e/pages.spec.ts`: every page so far (sign-in, sign-up, unread, entry, starred, today, all,
  feed, folder, every empty state, drawer open, add feed, feed edit, feed unsubscribe, folder edit,
  folder delete, OPML, settings,
  admin users, admin invitations, 404) in every project: axe passes, screenshot written.

Gate passed (2026-11-25, after the review fixes): `bin/test-all` — SQLite 447 examples (2 min 22 s), PostgreSQL 447 examples (2 min 10 s), Playwright 651 passed (539 SQLite full matrix in 4.4 min + 112 PostgreSQL subset in 56 s), 86 skipped (64 + 22: JavaScript-only tests in the `no-js-*` projects, the no-JS walk in the others, phone- or pointer-only tests, the drawer page at 1200 px and wider), 0 failed, none flaky; `bin/smoke-container` — passed, image 115 MB, `uid 10001`. The screenshots of all nine projects were reviewed, including the populated Starred and folder pages, the admin tables as cards on phones and the shortcuts section in Settings; nothing broken. The first run after the review fixes failed 2 of 539 Playwright tests (two timing gaps, see the review list below); both were fixed before this run.

Owner's answers (2026-11-25):
- **ADR-0002 amended**: `list-state` puts the focus back on the control with the same id after a frame renders, or on the frame's heading, and shows the reader's error line when a reader form gets no answer (network error). `modal` focuses the new page's `h1` after its redirect visit.
- **The phone's back link keeps the list**: it targets `article_reader` with `data-turbo-action="advance"` (still a plain link to the scope URL); on the phone the hidden list is `visibility: hidden` instead of `display: none`, so it keeps its scroll position. ADR-0003 has a dated line.
- After trying the build (owner's requests):
  - **Tooltips** for the icon buttons of the list header and the reader toolbar: the button's `aria-label` in a CSS `::after` tooltip (after a short hover with a pointer, at once on keyboard focus), with the key from `data-key` while the `keyboard` controller runs. Not a `title` attribute.
  - **Star icon**: the owner found the bookmark under the name "Star" misleading and left the choice open. The reader button and the sidebar now use `star`, since "Star" is the app's word throughout (URL `/starred`, `user_entries.starred`, the `s` key, the ADRs). German follows: "Merken" / "Gemerkt" (was "Gespeichert"; the unsubscribe note said „Markiert“). ADR-0015 has a dated line.
  - **Mark unread / mark read**: a closed envelope (`mail`) and an open one (`mail-open`), the owner's choice; ADR-0015 has a dated line.
  - **Previous/next links on the phone only** (owner's choice): beside the list, the list is the way on; `j`/`k` still click the links. ADR-0003 has a dated line.
  - **Keyboard shortcuts can be turned off** (Sol's review, WCAG 2.1.4; owner's answer): a switch in Settings (`users.keyboard_shortcuts`, on by default, `/settings/shortcuts`), with the list of shortcuts beside it; `?` still opens the help dialog while they are on. Turned off, the `keyboard` controller is not attached, the help dialog is not rendered and the tooltips name no key. ADR-0002 has a dated line.
  - **Admin tables on phones**: rows as cards (owner's answer to Sol's finding 12), each value under its column's name; no table scrolls sideways.
  - **Unstar in Starred**: the article stays open and its card is hidden; starred again, the card shows again, also after a reload and without JavaScript. `Scope#keeps?` decides it: the open entry's card renders with `hidden` and the reader with `data-unlisted`, which `list-state` follows when the reader frame renders. With the last card hidden, "Nothing starred yet" shows: Starred renders its empty state with its cards, and a CSS `:has()` rule shows it while no card is visible. ADR-0003 has a dated line.

Deviations and readings:
- "Mark all read" is an icon button (`check-check`) in the header of every list with cards, opening a `popover` confirmation with the form (ADR-0002's confirmation pattern). demo.html has no such button. Without cards there is no button (nothing to mark).
- `up_to` is `MAX(user_entries.id)` over the list's rows, as ADR-0028 says: one `maximum` per page render, checked with `full_scan?` per list in `lists_spec`. On PostgreSQL it fetches heap rows for unread, starred and feed lists (the indexes do not hold `id` there); bounded by the user's rows in the list.
- demo.html's reader toolbar has a bookmark ("Artikel speichern") and a check ("Als gelesen markieren"), and its sidebar says "Gespeichert"; Hedgerow has a star ("Star" / "Merken", pressed: accent colour and the icon filled), the envelopes, and "Starred" / "Gemerkt" (owner's requests above). The empty Starred list keeps the design system's `empty-saved.svg`. An entry opened by a click is read, so the toggle usually shows "Mark unread".
- The reader's actions are a `div role="group"` (was a `nav`): they hold forms now, not only links.
- Folders: a form button with `aria-expanded` and `aria-controls` replaces 1.4's `<details>`/`<summary>`; storing the state without JavaScript needs a POST. The form sends the state it wants (`collapsed=1|0`), so a replay changes nothing.
- `j`/`k` do nothing without an open entry (the gate says "following those links"); the reader's previous/next links are the source of truth.
- Turbo's default `forms.submitter = "disabled"` disables the pressed button while its form is sent, which drops the focus to `<body>` before the frame renders: `list-state` remembers the focused control on `submit` (capture phase: the frame's own form observer stops the event from bubbling) and on `turbo:before-frame-render`.
- Turbo 8.0.23 leaves an unhandled `AbortError` when a frame visit with `data-turbo-action` is replaced while Turbo re-reads its answer for the history entry (`j` held down, a quick second click). `list-state#ignoreAbort` drops an unhandled `AbortError` only within a second after a reader request was cancelled (any other is reported, Astra's finding 8); `e2e/reading.spec.ts` reproduces the window deterministically (it failed 3 of 3 before the handler) and checks that an unrelated `AbortError` still surfaces. Draft: `docs/upstream/turbo-frame-advance-abort.md`.
- Turbo 8.0.23 records a frame visit in the history with a visit of its own after the second read, and that visit stops a Drive form submission in flight: Mark unread sent within those milliseconds after an article rendered is cancelled (the gate's first run caught it on tablet). No workaround, the window is too short to hit by hand; the tests that do this wait for the visit's `turbo:load` (`recorded` in `reading.spec.ts`). Added to `docs/upstream/turbo-frame-advance-abort.md`.
- The Stimulus controllers are imported after the page loads (`eagerLoadControllersFrom` uses dynamic `import()`), so a first tap can come before `list-state` connects. The gate's first run caught it: `list-state` then skipped a correct answer as superseded. Until it has seen a reader visit, every answer renders now.
- Marten's `maximum`/`minimum` parsed the answer as `Int32` and fell back to `Float64` (an id above 2^53 came back wrong), and `none.maximum` answered the whole table's maximum: `src/ext/marten_query_aggregate_int64.cr`, spec `spec/hedgerow/aggregate_int64_spec.cr` (failed before the patch). Draft: `docs/upstream/marten-aggregate-int64.md`.
- The "Load more" URL is written by hand (`?before=<unix>,<id>`): `URI::Params` encodes the comma as `%2C`, ADR-0003 writes the cursor with a comma. All values are numbers.
- `e2e/feeds.spec.ts` adds by site address through `/discovery/anchors.html` (a page that links one feed): `/discovery/site/` relies on the well-known paths at an origin's root, which the shared fixture server does not have (it is covered in `spec/apps/fetching/discovery_spec.cr`).
- The 404 page (`src/templates/404.html`, Marten's `PageNotFound` renders it) uses the sign-in card layout; it also answers another user's feed, folder or entry, so it says "or it belongs to someone else".
- "Every empty state" in the page walk: `no-feeds-page`, `unread-empty-page`, `starred-empty-page` and `all-empty-page` ("No articles here": an empty folder with `?show=all` for a user who has a feed elsewhere; the plain `folder` page shows "All caught up").
- Found while reviewing the screenshots, from 1.1: on the phone the invitations table broke "November" inside the word (`.app-table td:first-child { overflow-wrap: anywhere }` was meant for the e-mail column). The rule is now `.app-table-email` on the e-mail cell. Since the review, the admin tables are cards on phones (owner's answer above).
- Found by the owner starting `bin/dev` on a database with folders: Marten's SQLite schema editor adds a column by rebuilding the table, and with `foreign_keys=true` the rebuild's `DROP TABLE` left deferred violations for the subscriptions in folders, so `COMMIT` failed ("FOREIGN KEY constraint failed"); every spec and e2e database starts empty, so the gate did not see it. `src/ext/marten_sqlite_add_column.cr` uses SQLite's `ALTER TABLE … ADD COLUMN` when SQLite allows it (as Marten does on PostgreSQL); `spec/hedgerow/sqlite_add_column_spec.cr` failed with the owner's error before the patch. A `.backup` copy of the owner's dev database migrated afterwards with its folders, subscriptions and `foreign_key_check` intact (the dev database itself was not touched; the failed migration had rolled back). Draft: `docs/upstream/marten-sqlite-add-column.md`.

Review (Sol: gate, authorization, security; Astra: architecture, queries, Turbo), 2026-11-25. Every fixed bug has a spec or Playwright test that failed on the old code:
- Sol 1 / Astra 6, history test clicked the Next link that wide screens hide: **fixed** (the test). Wide screens open the next card, the phone uses the link; Back, Forward, reload and deep link kept; it now also checks Back after Mark unread.
- Sol 2 / Astra 11 (second half), tooltip test sampled CSS before the stylesheet applied: **fixed** (the test). It polls the first state and counts a tooltip as shown only with generated content.
- Sol 3 / Astra 4, folder toggle could undo a concurrent rename (`update!` writes every column): **fixed**. The toggle updates `collapsed` and `updated_at` through the user's folder query; `handlers_spec` interleaves a rename and failed before.
- Sol 4, focus fell to `<body>` on the phone's pane switches and after Mark unread / Mark all read: **fixed**. Opening an article on the phone focuses its heading, Back to the list focuses the card it came from, and a form that leads to another page focuses that page's `h1`; `reading.spec` "the focus follows the reader" failed before (phone and desktop).
- Sol 5, single-key shortcuts from anywhere: **fixed** as the owner decided (switch in Settings, list there). The keys test now presses all six keys in a text field, in the help dialog and with the Mark all read popover open, with a middle article open (both neighbour links exist); help dialog focus on open and back on close; a test turns the switch off and checks that no key acts. `settings_spec` covers the setting.
- Sol 6, an item arriving between the page query and `MAX(id)` could be marked read unseen: **fixed**. `up_to` is read before the page; `actions_spec` interleaves an ingest at `:list_first_read` and failed before.
- Sol 7, bulk-read spec weaker than ADR-0028: **fixed** (coverage). 36 items through `Feeds::Ingest`, the largest id off the first page, the rendered form of a feed and a folder list with `?show=all` and an open article, the exact cutoff, a week-old item ingested after the render, a second subscriber untouched, the return URL with `show=all` and the article still open; `-1` marks nothing, `2^63` and larger answer 400, `Int64::MAX` marks all.
- Sol 8 / Astra 3, a pending page frame lost the open card at a page boundary: **fixed**. After each reader visit `list-state` gives the pages not loaded yet the open entry as `current=` (a page already loading switches to eager loading, else Turbo 8 finishes the old URL) and sets the Mark all read form's `next` to the reader's URL; two Playwright tests (page boundary with the page request held; Mark all read after `j`) failed before.
- Sol 9 / Astra 9, exactly 30 rows offered an empty next page: **fixed**. The page query reads one row more; a cursor past the end shows "No more articles here" with a link back; `pagination_spec` failed before.
- Sol 10, authorization and replay coverage: **fixed** (coverage). Later-page frame requests with valid cursors and another user's entry, feed or folder; reading actions and Mark all read on a row kept after unsubscribing, in Starred and All; a second identical post leaves `updated_at` as the first left it; the rendered Mark all read and folder forms with a foreign `next` and a foreign `Referer` return only to local paths.
- Sol 11 / Astra 11 (first half), page walk order-dependent and the refresh test stopped at the notice: **fixed**. Starred and the folder page use fresh accounts with a starred article and a feed in the folder; the refresh test gives its feed a URL of its own and waits until the worker has fetched it again (the fixture server counts requests per URL, `/requests?resource=`).
- Sol 12, phone Invitations clipped Revoke: **fixed** as the owner decided (rows as cards). The page walk checks that every visible table button lies inside the viewport; it failed before (402 px of 390).
- Astra 1, a late Star answer put the previous article back under the current URL: **fixed**. `list-state` records the entry of each reader visit and does not render a form answer for another entry (`data-entry`); the change still counts (sidebar reload). A test with the star answer held failed before. The first gate run after the fixes found two timing gaps in this work (a controller that connects after the first tap; a sidebar reload that hides the list before the reader renders and so drops a card's focus); both are fixed, and the focus tests passed 160 of 160 repeated runs on four projects.
- Astra 2, lazily loaded cards side by side: **fixed**. `.app-list-more` is a block, only its link is centred; the pagination test checks that cards 31 and 32 stack inside the list; it failed before.
- Astra 5, the SQLite folder migration could not roll back on a populated database: **fixed**. `src/ext/marten_sqlite_add_column.cr` also drops a plain column with SQLite's `DROP COLUMN`; `spec/hedgerow/sqlite_add_column_spec.cr` failed before; the upstream draft covers both directions.
- Astra 7, a plain-text 502 left Star silently unchanged: **fixed**. The reader's error line also shows for a failed answer that is no HTML page; a test answering 502 `text/plain` failed before.
- Astra 8, every unhandled `AbortError` was suppressed: **fixed** (see the Turbo deviation above); a test with an unrelated `AbortError` failed before.
- Astra 10, `MAX(id)` scans on SQLite's busiest lists (about 11 ms at 200,000 rows): **rejected**. `ORDER BY id DESC LIMIT 1` is faster on SQLite, but on PostgreSQL it walks the primary key backwards past other users' rows; `lists_spec`'s plan check flagged a full scan with it. 11 ms per page render is acceptable.
- Astra's notes, kept for Stage 3 and 2: the bulk UPDATE took 0.84–1.01 s on SQLite and 4.09 s (233 MiB WAL) on PostgreSQL for 200,000 rows; a replay should omit the form's `next`; toolbar updates should stay entry-specific.

Notes for later phases:
- Every reading action is a plain `POST` that can be sent twice: `/entries/<id>/<star|unstar|read|unread>` (`entries:change`, route parameter `entry_change`; later `/entries/<id>/full-text` and `/position` do not collide), `<scope>/mark-read` (`scopes:mark_read`, `feeds:mark_read`, `folders:mark_read`, `up_to` required) and `/folders/<id>/toggle` (`collapsed=1|0`). Stage 3 replays them as they are. They redirect to `next` when it is a local path (`Hedgerow::RedirectBack#back_or`, `Hedgerow.local_path?`), else a default.
- Mark-read handlers subclass the list handlers (`ScopeMarkReadHandler < ScopeHandler`, …) through the `Reader::MarkRead` concern; a subclass of a Marten generic handler must restate `lookup_param` (a class variable whose value is not inherited).
- Ids the keyboard and focus rely on: `#reader-star`, `#reader-read`, `#reader-prev`, `#reader-next`, `#reader-original`, `#reader-title` (`tabindex="-1"`), `#list-title`, `#folder-toggle-<id>`, `#reader-action-error`; `data-entry` on `.app-reader-inner` tells `list-state` which article an answer is for. The `keyboard` controller clicks them; keep the ids when the toolbar changes (Stage 2's full text, Stage 4's AI buttons).
- `list-state` restores focus only within the frame that rendered and only when the focus fell to `<body>`; a new frame that should keep focus needs ids on its controls.
- Pagination frames are `list-after-<user_entries.id>`, nested page by page; a later page answers inside a frame of the id the previous page named. Stage 3's swipe and reading position should use the reader's links, not the list.
- `SpecPlans.maximum_sql` and `SpecPlans.update_sql` give the SQL of a query set's `maximum` and `update` for plan checks.
- A form that should update the reader must answer with the entry it acted on (redirect to that entry's URL): `list-state` does not render an answer for another article than the one the reader went to last. Stage 2's full-text toggle and Stage 4's AI buttons fall under this.
- The fixture server answers `/requests?resource=<path?query>` with the request count for that exact URL; give a test's feed a unique query to count its fetches.
- `watchErrors(page, ignore)` takes a URL pattern for responses that are expected to fail (the fixture feeds' images on `feeds.example`).
- `e2e/pages.spec.ts` entries take `as: "fresh"`, `prepare`, `status` and `only` (a project filter).
- `spec/fixtures/opml/subscriptions.opml`: two fixture-server feeds (`?opml=1`), one in the folder "Morning reads".
- SQLite migrations: only `add_column` of a plain column (not primary key, unique or reference; nullable or with a default) avoids Marten's table rebuild. `change_column`, `remove_column`, unique constraints and a reference column still rebuild, and on a table other rows reference they fail at `COMMIT` once the database has data (`docs/upstream/marten-sqlite-add-column.md`). Prefer a new nullable or defaulted column; if a rebuild is unavoidable, extend the patch first (SQLite's procedure: foreign keys off outside the transaction, `PRAGMA foreign_key_check` before the commit).
- Every spec and e2e database is migrated empty. 1.6 (deploy) should upgrade a database with data from the previous release (a fixture database, or the smoke container started on one), so a migration that only fails with rows is caught before an owner finds it.

- [x] Forms and handlers: `/entries/<id>/star`, `/unstar`, `/unread`, `/read` and
      `<scope>/mark-read` (`up_to` = largest `user_entries.id` at render, ADR-0028) — all `POST`,
      CSRF, redirect back
- [x] Star button states from the design system (pressed, not pressed, pending via `aria-busy`
      during submission, error message on failure); mark unread navigates to the scope URL
      (`data-turbo-frame="_top"`)
- [x] Cursor pagination with a lazy `turbo-frame` and a "Load more" link
- [x] Stimulus `keyboard` controller and its help `<dialog>`
- [x] Browser coverage for the feed pages from 1.3
- [x] `e2e/pages.spec.ts` complete for Stage 1
- [x] Folders remember collapsed or expanded on the server (owner, 2026-11-25): a `folders` column,
      a `POST` toggle that works without JavaScript (CSRF, redirect back), the sidebar renders `open`
      from it; specced in `handlers_spec` and in `e2e/reading.spec.ts` (collapsed stays collapsed
      after opening an entry and after a reload)

> **Prompt:** Implement Phase 1.5 of docs/PLAN.md. Read AGENTS.md, docs/ARCHITECTURE.md and
> ADR-0002, 0003, 0006, 0020 and 0028 first. Build each action as a form that works without JavaScript
> first, then check it under Turbo. The state-changing methods already exist on `UserEntry`; call
> them, do not write new updates. Finish with the page walk and look at the screenshots yourself:
> report anything that differs from docs/design-system/demo.html. Done when `bin/test-all`
> passes; tick boxes, write the gate record, report blockers. Do not commit.

### Phase 1.6: Deploy and documentation

Read first: ADR-0009, 0016, 0017, 0019, 0024, 0025.

Gate: `bin/test-all`, `bin/smoke-container` (extended) and
`meridian plan --config .meridian/deploy.example.yml` plus the same for
`deploy.postgres.example.yml`, all passing. Nothing is deployed in this phase unless the owner
asks. The gate record says per way of running it (ADR-0016) "tested by smoke-container",
"deployed <date>" or "not run"; the Meridian ways stay "not run" until the owner deploys.
- `bin/smoke-container` now also serves `spec/fixtures/feeds/` from a Caddy container
  (`caddy file-server`, the image `deploy/compose.yml` uses) named `hedgerow-fixtures`, on a Podman
  network that each Hedgerow run joins, and sets
  `HEDGEROW_ALLOWED_PRIVATE_NETWORKS=hedgerow-fixtures` (ADR-0009; the host's loopback stays
  unreachable). With it:
  1. the single container with SQLite and `HEDGEROW_INSECURE_HTTP=true`: the start-up warning is
     logged; `bin/manage create_admin --password-stdin` through `podman exec`; `e2e/container.spec.ts`
     (admin signs in, adds a fixture feed, sees entries, signs out); a restart keeps the data;
     without `HEDGEROW_INSECURE_HTTP` a plain-HTTP page answers 403 and `/health` 200;
  2. `deploy/compose.yml` with `HEDGEROW_DOMAIN=localhost` on ports 8080/8443 (Caddy's local CA,
     Playwright with `ignoreHTTPSErrors`): the same spec over HTTPS, cookies `Secure`, HSTS present;
  3. the same with `HEDGEROW_WORKER=external` and a second container running `bin/manage worker`.
- **Upgrade check** (added from the 1.5 notes: every spec and e2e database is migrated empty, and the
  owner's populated development database found a SQLite migration that fails only with rows):
  `bin/smoke-container` builds the previous release (`SMOKE_UPGRADE_FROM`, for now `820c8d2`,
  Phase 1.4; a release tag replaces it), migrates a fresh database with it on SQLite and on
  PostgreSQL, fills every table with synthetic rows (users, sessions, folders, subscriptions in
  folders, feeds, entries, user_entries read and starred, invitations), runs the current
  migrations, checks `PRAGMA foreign_key_check` on SQLite and the row counts, then signs in and opens
  a list page against the upgraded database. It must fail on the migration bug 1.5 patched (checked
  once by building without `src/ext/marten_sqlite_add_column.cr`).

Gate passed (2026-11-26, again after the review fixes below): `bin/test-all` — SQLite 448 examples (2 min 23 s), PostgreSQL 448 examples (2 min 13 s), Playwright 651 passed (539 SQLite full matrix in 4.4 min + 112 PostgreSQL subset in 56 s), 86 skipped (as in 1.5), 0 failed; `bin/smoke-container` — passed twice in a row (81 s and 81 s with the image layers and the previous release's image cached; image 115 MB, `uid 10001`, 12 spec runs each), and afterwards no `hedgerow-smoke*` or `hedgerow-fixtures` container or network, no new volume (the script compares the volume list) and no `tmp/smoke/` was left; `meridian plan --config .meridian/deploy.example.yml` and `… deploy.postgres.example.yml` — exit 0 (Meridian 0.1.0-alpha.3). The smoke runs used `SMOKE_HTTP_PORT=18080`: on this machine another program holds 8080 (the defaults stay 8080/8443). The six screenshots in `docs/screenshots/` were looked at: desktop and tablet show the list with an open entry, the phone the Unread list; light and dark; nothing broken.

Per way of running it (ADR-0016):
- One container, SQLite, `HEDGEROW_INSECURE_HTTP=true`: **tested by smoke-container** (warning logged, `create_admin` through `podman exec`, the admin adds a fixture feed, reads an entry and presses "Fetch now", the inline worker fetches again, a restart keeps the data; without the variable `/sign-in` answers 403, `/health` 200).
- One container behind the operator's TLS proxy (`HEDGEROW_TRUSTED_PROXIES` = the proxy's address): **tested by smoke-container**, as the upgrade check's sign-in (a Caddy container in front, on SQLite and PostgreSQL; no ignored `X-Forwarded-For`).
- `deploy/compose.yml` (Caddy, Hedgerow, PostgreSQL) over HTTPS: **tested by smoke-container** (`HEDGEROW_DOMAIN=localhost`, Caddy's local CA, the ports published on loopback only; `up --wait` returns with Hedgerow healthy; Hedgerow gets 40 s to stop; the spec checks for the run's HTTPS address the HTTPS URL, HSTS, and that `hedgerow_session` and `csrftoken` are set and every cookie is `Secure`; only Caddy's address is trusted: Hedgerow rate-limits by the client address Caddy sends, and ignores a forged `X-Forwarded-For` from the PostgreSQL container; the second fetch after "Fetch now" comes from the Hedgerow container, which logs that it runs the fetch loop).
- `deploy/compose.yml` with `HEDGEROW_WORKER=external` and a `bin/manage worker` container: **tested by smoke-container** (the worker logs `Fetching due feeds every 10 s in this process`, the web container does not; the second fetch after "Fetch now" of a URL unique to the way comes from the worker container's address in the fixture Caddy's access log; the other checks as above).
- Meridian, SQLite (`.meridian/deploy.example.yml`): **not run** (`meridian plan` only).
- Meridian, PostgreSQL (`.meridian/deploy.postgres.example.yml`): **not run** (`meridian plan` only).

Upgrade check, from `820c8d2`: on both databases the seed (`spec/fixtures/upgrade/seed.sql`) gives users 2, sessions 3, invitations 2, feeds 2, entries 5, folders 2, subscriptions 3, user_entries 8; the counts are the same after this release's migrations, `PRAGMA foreign_key_check` prints nothing, and the seeded German-speaking reader signs in through the TLS proxy and sees a seeded unread entry, the seeded folder and the feed's custom title. Since the review it also covers ADR-0016's one-release window: the previous release serves while this release's migrations run, its saved session still works and it marks an entry read on the new schema; this release takes over that session; README.md's backup runs while it serves and its restore refuses an empty, a cut-off and (PostgreSQL) a broken backup without changing anything, then brings back the state at the backup; finally the previous release starts on the migrated database (going back without a restore). Proof that it catches the 1.5 bug: built once with `require "./ext/marten_sqlite_add_column"` commented out, `bin/smoke-container upgrade` stopped at the SQLite migration with `Unhandled exception: FOREIGN KEY constraint failed (SQLite3::Exception)`, exit 1; the line is restored.

Deviations and readings:
- **`DATABASE_PASSWORD` is now `HEDGEROW_DATABASE_PASSWORD`** (owner, 2026-11-26), with no alias: Meridian passes a secret under its own name, and the unprefixed name broke ADR-0016's prefix rule. ADR-0005 and ADR-0016 have dated lines; `settings_spec` checks that the old name is ignored. The PLAN text of earlier phases keeps the old name as history.
- **Meridian's proxy range comes from the host, not from Meridian's docs** (owner: "best effort, and an upstream ticket"). Meridian neither pins nor documents the subnet of `meridian-proxy`. A `before_start` hook (`roles: [web]`) writes the host's actual subnet into the Podman secret `HEDGEROW_TRUSTED_PROXIES`, which `env.secret` passes to the app. Run by hand against a local network: the format string gives `10.89.2.0/24,` (the app drops the empty entry), `--replace` works twice. ADR-0024 has a dated line; drafts are in `docs/upstream/meridian-proxy-subnet.md` and `meridian-plan-omissions.md` (`plan` does not print `volumes`, `ports`, hook `roles:` or an accessory's `secrets:`, so a clean plan does not prove them).
- In the upgrade check the PostgreSQL password is inside `DATABASE_URL`, because `820c8d2` reads `DATABASE_PASSWORD` and this release `HEDGEROW_DATABASE_PASSWORD`.
- The seed is raw SQL outside `queries.cr`: test data, portable (no ids, natural-key subselects, `TRUE`/`FALSE`), not app code. It is written against `820c8d2`'s schema.
- The SQLite helper image `localhost/hedgerow-smoke-sqlite3:3.22.8` is `alpine:3.22.8` plus Alpine's `sqlite` package (the package version follows Alpine 3.22). It and `localhost/hedgerow:upgrade-from-<sha>` are built once and kept between runs; containers, volumes, networks and `tmp/smoke/` are removed on success and failure.
- The `@kept` check after the single container's restart expects "First post": "Second post" was opened, so it is read and leaves Unread.
- `e2e/container.spec.ts` signs out through the form's action, not its label, because the seeded reader uses German.
- Through a published port on this machine (Podman machine on macOS) Hedgerow saw `10.88.0.112`, an address of the container network, as the peer. The README tells the operator to take the address from the warning and publishes the port on `127.0.0.1` only, since that address can be the same for every connection through the port.
- The README leaves out the Stage 4 AI variables; they do nothing yet.
- README commands were run by hand (after the review again: the `umask` files, `up --wait`, the Compose and SQLite backups and restores including a refused one, `listmigrations` both ways, `--stop-timeout`, the single-container upgrade, the no-echo password pipeline against `podman exec -i` in place of `meridian exec`) with `HEDGEROW_DOMAIN=localhost` plus `HEDGEROW_HTTP_PORT=18080`, `HEDGEROW_HTTPS_PORT=8443` in `deploy/.env`, and host port 18000 instead of 8000 for the single container (a dev server holds 8000 here). The Meridian commands that need a server were not run.

Review (2026-11-26; Sol and Astra, `tmp/reviews/sol-1.6.md`, `astra-1.6.md`). Each fixed bug has a check; each check was run once with the bug put back and failed as shown (step of `bin/smoke-container`, or the same command against the committed file):
- **Backup and restore could destroy the last good copy** (Sol 1, Astra 2): backups go to a new file and replace the old one only when complete and checked; the PostgreSQL restore needs the dump's end marker and runs in one transaction; the SQLite restore checks the copy before an atomic `mv`. Check: the upgrade step above, and README.md must contain the commands the script tests. The old README commands: `the restore accepted an empty backup` (SQLite and PostgreSQL); the old README: all six tested commands missing. Running it by hand also showed psql's NOTICE and `setval` output on success; the README now silences it.
- **The Meridian restore named containers that don't exist** (Astra 1): the README stops and starts the systemd units `hedgerow-<colour in ~/.local/state/meridian/services/hedgerow/active-color>` and `hedgerow-worker` and uses `hedgerow-postgres` (Meridian's `Runtime::Paths.active_color_file`, `color.slug`). Not run: no server.
- **Compose trusted its whole subnet** (Sol 2): Caddy has the fixed address `172.28.53.10`, trusted alone (owner). Check: a forged `X-Forwarded-For` from the PostgreSQL container must be ignored; with the subnet trusted: `X-Forwarded-For from the PostgreSQL container (172.28.53.2) was believed`. The Meridian examples keep the subnet; the README says that other apps behind Meridian's Caddy are trusted too, and the upstream draft asks for a fixed Caddy address.
- **The worker check did not show who fetched** (Sol 3): the fetch loop logs `Fetching due feeds every 10 s in this process`, and the second fetch's `remote_ip` in the fixture log must be the fetcher's. Web inline and the worker idle: `hedgerow-smoke-compose-worker-1 runs no fetch loop`; web inline and the worker running: `hedgerow-smoke-compose-hedgerow-1 runs a fetch loop although HEDGEROW_WORKER=external`.
- **The HTTPS checks could pass without HTTPS or without the client address** (Sol 4): the spec's HTTPS assertions follow the run's address, not the page's, and need both `hedgerow_session` and `csrftoken`. Hedgerow must count the client address Caddy sends (the sign-in rate limit is `client_ip_address`'s consumer); with Caddy sending its own address: `a POST through Caddy did not get past the rate limit (wget: server returned error: HTTP/1.1 429 Too Many Requests)`. The second client is Caddy's own container through its listener: on this machine Caddy sees every connection through a published port as coming from its own address (rootless port forwarding), so the host can't be one. No bug was put back for the spec's two assertions; both are stricter than before.
- **Install commands** (Sol 5, 6, 8; Astra 6, 12, 13): no-echo password pipeline with `--password-stdin` for `meridian exec`; `umask 077` for `deploy/.env`, `hedgerow.env` and `backups/`; `meridian server bootstrap` first; `-f Containerfile`; `pg_isready -h 127.0.0.1` in Compose and the PostgreSQL example; Compose waits for Hedgerow's health check (`up --wait`), the single container for `/health`. Check: without the health check, `hedgerow is not healthy`. `.containerignore` became `.dockerignore` (Docker never read the old file, so `deploy/.env` went into its build context) and keeps `hedgerow.env` and `backups/` out too; on the old tree: `.containerignore would hide .dockerignore from Podman`. The TCP probe has no regression run: the socket-only start is a race.
- **Stop timeout** (Astra 7): Compose `stop_grace_period: 40s`, the README's `podman run --stop-timeout 40` and `podman stop` before `rm`; Meridian has no setting (README note, `docs/upstream/meridian-stop-timeout.md`). Check: `hedgerow stops after 10 s; the worker needs 35 s to finish a fetch`.
- **Compose** (Sol 11, Astra 8, 9): the README lists the settings `deploy/compose.yml` passes on and says what smoke runs; the project is `hedgerow-production`. Check: `deploy/compose.yml does not name its project hedgerow-production`.
- **Smoke run hygiene** (Sol 9; Astra 10, 11): ports on loopback, a random password, a lock, ports checked per step, containers removed with `-v` and a volume diff at the end. Checks: `a port of the smoke run is open beyond loopback`; `bin/smoke-container is already running (pid …)` (a stale lock is taken over); `volumes left behind: …` (four volumes, removed afterwards by id).
- **Compatibility window** (Astra 5): the upgrade step above. A migration that renames `user_entries.read`: `@open` failed (`1 failed`).
- **Docs** (Sol 7, 12; Astra 3, 14; Sol 10 in part): going back one version without a restore, restore only to undo data with the writers stopped, `listmigrations` after a failed migration, no `meridian rollback` with the `latest` tag, the PostgreSQL major-version boundary, the last-admin rule, the AGPL's section 13 in plain words, and the complete `LICENSE` of Lucide 1.37.0 (with Feather's MIT text). Check for the notices: the image must contain the MIT part; the committed file doesn't.

Rejected: the rename note (Sol 7, Astra 4; no release or tag exists, and no README or deploy file before this phase told operators to set `DATABASE_PASSWORD`); a hook that could store an empty secret (Sol 2; without the network `podman secret create` refuses the empty input with exit 125 and the deploy stops, run by hand); the image's Alpine packages and static libraries in the notices (Sol 10; ADR-0019's inventory is the repository and the build's downloads, and Hedgerow publishes no image); a deploy that passes `/health` while every page refuses (Sol 2; Meridian probes the container without the proxy's headers, so no other path can tell, and the README says how to read the address from the log); the subnet shared with a live deployment (Astra 11; on a collision `compose up` fails before anything starts).

A first real deploy checks by hand: DNS and ports 80/443 (rootless Podman needs `net.ipv4.ip_unprivileged_port_start` ≤ 80), the Let's Encrypt certificate, the image build's time and memory on the server or the image's architecture when Meridian streams one built on an arm64 Mac, that the hook's secret holds the real `meridian-proxy` subnet and the log shows no ignored `X-Forwarded-For`, that the `hedgerow` network exists before the migration hook runs (the README starts the accessory first), that the README's `--password-stdin` pipeline through `meridian exec` (here only against `podman exec -i`), the unit names and the `active-color` file the README's Meridian restore uses (read in Meridian's source), the client addresses in the log behind rootless port forwarding, and that the containers come back after a reboot (`podman-restart.service`, `loginctl enable-linger`; Meridian's own units).

Notes for Stage 2:
- `bin/smoke-container [single|compose|worker|upgrade]` runs single steps; `SMOKE_UPGRADE_FROM` (default `820c8d2`) becomes the tag of the previous release once there are tags. When it moves, check `seed.sql` against that release's schema and add rows for the tables and columns Stage 2 introduced (and their counts in `COUNTS`), so the next upgrade runs on data in them.
- A migration that rebuilds a SQLite table must pass the upgrade check; it fails there, not in the specs.
- The smoke fixtures are `spec/fixtures/feeds/`, served by Caddy as `http://hedgerow-fixtures/…`; full-text article pages for the container tests go there. The access log counts fetches per URL.
- A new setting goes into the README table and, if operators set it, into the pass-through list of `deploy/compose.yml`.
- `deploy/compose.yml` trusts Caddy's fixed address `172.28.53.10`, not its subnet; a new service there gets no trust and must not take that address.
- A new manage command or setting that operators use through Meridian must work without a TTY (`meridian exec`); a password goes in through `--password-stdin`.

- [x] `README.md`: what Hedgerow is, screenshots (from `tmp/screenshots/`, copied to
      `docs/screenshots/`), the three ways to run it with HTTPS (ADR-0016, 0024):
      `deploy/compose.yml` with Caddy (recommended), one container behind the operator's TLS proxy
      (`HEDGEROW_TRUSTED_PROXIES`, `X-Forwarded-Proto`; `HEDGEROW_INSECURE_HTTP` and its risk),
      Meridian; the first admin with `bin/manage create_admin` for each; the variable table from
      ADR-0016; invitations, `set_password`; retention and `bin/manage vacuum` (ADR-0025); backups
      (SQLite `.backup` and `pg_dump`); upgrading; reading LAN feeds with
      `HEDGEROW_ALLOWED_PRIVATE_NETWORKS` (a listed name is reachable from any feed); account
      deletion and export; what is not there (e-mail, search, sync API)
- [x] `deploy/compose.yml` for self-hosting: Caddy with automatic certificates, Hedgerow,
      PostgreSQL; `HEDGEROW_DOMAIN`, `HEDGEROW_HTTP_PORT`, `HEDGEROW_HTTPS_PORT`; pinned subnet
      preset as `HEDGEROW_TRUSTED_PROXIES` (ADR-0024) (owner, 2026-11-26 review: Caddy's fixed
      address in it, see the record). The root `compose.yml` stays the development
      database
- [x] `.meridian/deploy.example.yml` (SQLite volume in both roles) and
      `.meridian/deploy.postgres.example.yml` (PostgreSQL accessory); `HEDGEROW_TRUSTED_PROXIES`
      preset for Meridian's Caddy, value taken from Meridian's docs (none there: written from the host by a hook, see the record); `before_start` migration
      hook; `.meridian/deploy.yml` git-ignored
- [x] `e2e/container.spec.ts` and the extended `bin/smoke-container`
- [x] `docs/screenshots/` with one light and one dark screenshot per viewport

> **Prompt:** Implement Phase 1.6 of docs/PLAN.md. Read AGENTS.md and ADR-0009, 0016, 0017, 0019,
> 0024 and 0025 first. Use Meridian's docs at https://meridian-deploy.dev (deploy.yml reference and the Marten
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
  page with umlauts; a page whose paragraphs are only separated by `<br><br>` (the output has
  `<p>` elements); a page with `<base href>` on another path, whose relative image and link URLs
  resolve against it; a page with no article (under 200 characters, `failed`). Every case: all
  `expected.txt` lines present, no `absent.txt` line present, output passes the sanitizer
  unchanged.
- `spec/apps/extraction/paywall_spec.cr`: JSON-LD `isAccessibleForFree` as `false`, `"False"` and
  inside `@graph` means paywalled; `true` or absent does not.
- `spec/apps/extraction/robots_spec.cr`: `Disallow`, `Allow` precedence, wildcards and `$`,
  the `Hedgerow` group over `*`, a missing robots.txt allows, a 5xx disallows, a 24 h cache.

Gate passed (2026-11-28, after the review fixes): `bin/test-all` — SQLite 531 examples (2 min 29 s), PostgreSQL 531 examples (2 min 22 s), Playwright 651 passed (539 SQLite full matrix in 4.2 min + 112 PostgreSQL subset in 56 s), 86 skipped (as in 1.5), 0 failed, 11 min 57 s in all. The first pass (2026-11-27, before the reviews) had 497 examples per database and the same Playwright counts.

The specs: `spec/apps/extraction/readability_spec.cr` (the eight fixture cases with the PLAN's extra
assertions per case, each also checked for the same links, images, code blocks, tables and headings
before and after sanitizing; `<base>` edge cases, a page that isn't valid UTF-8, paragraphs directly
in `<body>`; one example per Readability.js rule the review found missing; the work limit; the
hostile pages and the generated large page), `paywall_spec.cr`, `robots_spec.cr`, and the specs of
the three patches in `spec/hedgerow/` (`lexbor_bounded_parse_spec.cr`, `iconv_skip_invalid_spec.cr`,
`uri_port_overflow_spec.cr`).

Review (2026-11-28, two reviews). Every fixed bug has an example that fails on the code before the
fixes; 32 examples do. The new ones that pass there guard new code: the work counts, the sanitizer
structure check, a fragment parse after a bounded one, JSON-LD only, the scheme and host cache key.
- **Hostile input outside the budget.** `<noscript>` content was parsed again without limits (150,000
  escaped `<option>`: minutes); now lexbor's own elements are used, since it parses without
  scripting. lexbor is also quadratic in the attributes of one tag (20,000: 0.5 s; 400,000:
  minutes), and it keeps about 200 bytes per element outside the GC (1.7 million `<a>`: 352 MB).
  `Lexbor::Parser.bounded` now also refuses a tag with more than 128 attributes and a page with more
  than 300,000 nodes, from a token callback between lexbor's tokenizer and its tree.
- **Exceptions where nil was promised.** A port beyond Int32 made Crystal's `URI.parse` raise
  `OverflowError`: in a `<base href>`, in robots, and inside the sanitize shard, where
  `Sanitizer.clean` turned it into `Refused`. Patch `src/ext/crystal_uri_port_overflow.cr`, draft
  `docs/upstream/crystal-uri-port-overflow.md`.
- **Readability.js.** The port follows 0.6.0, not 0.5.0 (its `NEGATIVE`, text-density and data-table
  rules were already 0.6.0's); the header and `THIRD_PARTY_NOTICES.md` now say so. Brought in line
  with it:
  - `<div>` paragraphs become `<p>` (conditional cleaning deleted them);
  - `<form>` and `<fieldset>` are cleaned conditionally, not stripped;
  - only the first `<h1>`/`<h2>` that repeats the title goes, by similarity;
  - a paragraph scores from 2 points, and `<html>` isn't scored;
  - `<a>`, `<del>` and `<ins>` are phrasing only when their content is;
  - `ancestor?` looks 3 levels up, and `href="#"` counts as a whole link;
  - the share cleanup spares the top-level blocks;
  - scripts go before `<br>` chains are read, and `<font>` becomes `<span>`;
  - empty blocks are removed and single-cell tables unwrapped;
  - data tables are judged once per table, with rowspan, colspan, summary and caption;
  - `<noscript>` images replace their placeholder, and an image with only a srcset gets a `src`.
- **Running out of work** threw away an earlier attempt's article; now it counts. `extract` takes a
  `work_limit`: the spec holds the large page to 5 million units and each fixture to 30,000.
  `Budget` yields the fiber every 250,000 units.
- **Robots.** An unreachable robots.txt (5xx, 429, another status, a network error) now raises
  `SafeHTTP::Error` instead of returning false, so 2.2 can retry instead of marking the entry
  blocked. robots.txt is read up to 512 KB (RFC 9309 2.5); a larger one disallows everything and is
  cached. Also fixed: matching was O(pieces × offset) (`String#index`), a lone CR now ends a line,
  and unreserved percent-escapes are decoded and hex digits compared in any case.
- **Paywall.** JSON-LD that doesn't parse (trailing comma, CDATA, comments) is searched for the
  declaration, and `"https://schema.org/False"`, `{"@value": false}` and `[false]` count.
- **Encoding.** `SafeHTTP::Result#text` reads the 17 WHATWG labels of windows-1252 (`iso-8859-1`,
  `latin1`, `us-ascii`, …) as windows-1252, as browsers do; since Phase 1.2, € and „“ had become C1
  control characters. The `latin1` fixture now has them.
- **Smaller:** `absolutize` and `<base>` resolve through `Sanitizer.url`; the licence header is the
  verbatim Apache notice; a fixture name that is also a real blog's was renamed; the spike file is
  deleted (`git show 7d93e5c:docs/spike/own_extractor.cr`).

Measured (release build on macOS arm64, a scratch bench outside the repository, after the review):
- **Fixtures**, 100 runs each: **median 0.24 ms, worst 1.8 ms** (over all 800 runs; the slowest
  case, `news`, has a median of 0.37 ms).
- **The spike's private pages** (`../hedgerow-private/spike`, read-only, its `score.cr` not run), by
  score.cr's recall against the same references: all 29 keep their verdict. The 26 full pages are
  still full, three with higher recall (0.96–0.98 to 1.00); the partial page (0.71) and the two
  paywalled pages are unchanged, and so are the `<pre>` counts. Image counts changed on six pages.
  Four now match Readability.js where the spike kept more (x02-1 and x02-2: 0; x03-1 and x03-2: 8).
  p03-1 and p11-1 lose the author avatars of a byline `<dl>` (3 to 1, 8 to 7): with the 2-point
  paragraph score their `<section>` beats its `<article>` by 0.7, and Readability.js keeps the
  `<article>` only because it finds "text" in its `sm:text-lg` class, a utility token deviation 1
  ignores. Median 2.4 ms, worst 13.3 ms, at most 587,392 units of work. The deepest DOM is 25
  elements (median 16); no page has an `<option>`.
- **The generated large page** (1.16 MB: a 500-link nav, 300 paragraphs, 50 highlighted `<pre>`,
  about 40,000 elements; in the spec): 94 ms, 3,978,109 units.
- **Hostile pages**: the slowest is 5 MB of `<br>` with 128 attributes each, the most the parse lets
  through: 451 ms, and the work limit stops a later attempt. 1.7 million `<a>` and 5 MB of
  `<div></div>` at depth 250 (423 ms and 434 ms before) are now refused by the node limit in 36 ms
  and 109 ms. 100,000 nested `<div>` (1.1 MB) are refused by the parse in 2 ms (lexbor alone takes
  9.1 s), 100,000 attributes on one tag in 0.2 ms, and a `<select>` with 600,000 options before
  parsing (2,000 options parse in 12 ms). 150,000 escaped options in `<noscript>`: 11 ms. A 1 MB
  `data-src` that looks like a srcset: 13 ms.
- **`WORK_LIMIT` = 10,000,000 units**: one per node visited, per byte of text built and per byte of
  each parse after the first (the first parse is bounded by its own limits). That is 17× the
  heaviest spike page and 2.5× the generated page. Running it out takes at most 0.45 s of CPU; the
  extraction yields to other fibers every 250,000 units on the way.

Proof runs, each change turned off once with the spec run and the file restored afterwards (all on
the final code before the review):
- deviation 1 (utility tokens) off: `utility-css` misses one of its expected sentences;
- deviation 2 (`<pre>` and data tables) off: `link-heavy-code` loses its `<pre>` and a line of its code;
- `replace_brs` off: `br-paragraphs` keeps a line from `absent.txt`, and its lines are not in `<p>`;
- `<base href>` off: `base-href` resolves the image against the page URL;
- the iconv patch off: `latin1` loses a space ("oder gelegt"), and the three iconv specs fail;
- the depth check of `Lexbor::Parser.bounded` off: two of its examples fail; the `<option>` count
  off: one fails.
After the review, the new examples ran once against the code from before it (with only the
`work_limit` argument added so they compile): the 32 above fail there.

Bugs found on the way:
- **The spike hung on a page whose paragraphs sit in `<body>`.** `<body>` scored highest, and the
  spike moved it into the container it then appended to `<body>`: a cycle, and `append_child` never
  returned. As in Readability.js, `<body>` (or `<html>`) as top candidate now means no candidate.
- **Decoding with `invalid: :skip` lost a character about every kilobyte** (Crystal's
  `Crystal::Iconv#handle_invalid` skips a byte on `E2BIG`). `SafeHTTP::Result#text` decodes every
  page and feed that isn't UTF-8 that way, so this has been there since Phase 1.2. Patch
  `src/ext/crystal_iconv_skip_invalid.cr`, draft `docs/upstream/crystal-iconv-skip-e2big.md`.
- **lexbor's parse is quadratic** in nesting depth (each block start tag walks the stack of open
  elements), in the options of one `<select>` (each insertion runs the selectedness algorithm over
  all of them) and in the attributes of one tag (each is compared with the earlier ones): minutes
  for 5 MB. Patch `src/ext/lexbor_bounded_parse.cr`: `Lexbor::Parser.bounded` refuses more than
  2,000 `<option>` before parsing, parses in 1 KB chunks and stops beyond 256 open elements, and
  refuses more than 128 attributes on a tag or 300,000 nodes. It reads struct offsets of lexbor
  3.0.0, checks them against each other at runtime, and puts the tree's token callback back after
  the parse. Draft `docs/upstream/lexbor-quadratic-parse.md`.
- **Crystal's `URI.parse` raises `OverflowError` on a port of ten digits or more**, not `URI::Error`
  (above).
- **Smaller ones in the spike:** lexbor's `Scope` climbs every ancestor when it is created, so each
  `scope.any?` cost O(depth) (now one iterative walk, which counts the work); the lazy-image regexes
  backtracked on a long attribute (now the same checks on whitespace tokens); a string with invalid
  UTF-8 made `Regex` raise (`extract` scrubs it first).

For 2.2:
- `Extraction::Readability.extract(html, url) : Article?` (`title`, `html`, `text_length`). Pass
  `SafeHTTP::Result#text` and the final URL, `result.url.to_s`, here and to `Sanitizer.clean`.
  **nil means failed**: more than 5 MB, nesting beyond 256 elements, more than 2,000 `<option>`, a
  tag with more than 128 attributes, more than 300,000 nodes, more work than `WORK_LIMIT` before any
  attempt found an article, a parse error, or under 200 characters of text. `Article#html` isn't
  sanitized yet: store `Fetching::Sanitizer.clean(article.html, url)`, which can raise `Refused`
  (count that as failed). `text_length` is measured before sanitizing. `extract` reads no headers:
  the pipeline checks the Content-Type and the status (401, 402, 403 paywalled; 5xx retry; 404
  failed).
- `Extraction::Paywall.declared?(html)` reads JSON-LD only (anywhere in it, `@graph` and `hasPart`
  too, and JSON-LD that doesn't parse). A page the bounded parse refuses gives false, and `extract`
  gives nil for it too; `extract` itself knows nothing about paywalls, so the pipeline calls both.
- `Extraction::Robots.allowed?(url, deadline)`: true or false is a real answer (2xx rules, 4xx allow
  all, over 512 KB disallow all), cached for 24 h under `robots:<scheme>://<host>:<port>`. It
  **raises `Fetching::SafeHTTP::Error`** when robots.txt is unreachable (5xx, 429, another status, a
  network error, too many redirects) and caches nothing then: treat it like a failed fetch (retry),
  not as `blocked`. `SafeHTTP.get` follows redirects itself, so robots is checked for the entry URL
  only; decide whether to check the host of `result.url` after the fetch too. The cache is Marten's
  memory store, which never evicts: one entry per article host.
- An extraction runs on the calling fiber but yields every 250,000 units: a hostile page takes up to
  about 0.45 s of CPU, a real one up to 13 ms (both release). That matters for the inline worker and
  the lazy frame.
- **Feed discovery (`Fetching::Discovery`, Stage 1) parses the page it fetched with `Lexbor.new`**:
  a page with 100,000 nested `<div>` holds that request for about 9 s, one with hundreds of thousands
  of `<option>` or of attributes on one tag for minutes. Not changed here (not on this checklist);
  `Lexbor::Parser.bounded` is a one-line switch. `Fetching::Sanitizer` is not affected: libxml2's
  first pass stops at its own depth limit and drops `<select>` (40,000 nested `<div>`: 2 ms, 20,000
  options: 25 ms, release).

Open questions for the owner:
- No ADR was edited by this phase. ADR-0012 differs from the last commit in the working tree (lines
  18–19 and 46–48), but that change is older than the phase (the first record said "no ADR was
  edited" without mentioning it). If it is yours, it may want a dated "Corrected" line as ADR-0009
  and ADR-0019 have.
- Microdata (`itemprop="isAccessibleForFree"`) is not read; only JSON-LD.
- ADR-0012's known gaps could name the limits above.
- A robots.txt behind more than 5 redirects raises, as an unreachable one does; RFC 9309 would allow
  reading it as "unavailable" (allow all).
- The number of robots rules isn't capped. A hostile 512 KB robots.txt (37,449 rules `/*z`) against
  an entry URL at its 2,048-character limit takes up to 98 ms per `allowed?` call, and 568 ms when
  every character is non-ASCII (release, no yield). A cap (beyond N rules, disallow all, as for the
  size) or a `Fiber.yield` every 1,000 rules is one line each.

- [x] `src/apps/extraction/readability.cr` from `docs/spike/own_extractor.cr`, with the Apache-2.0
      notice; `THIRD_PARTY_NOTICES.md` updated
- [x] Close two gaps of the spike, as Readability.js does: `<br><br>` chains become `<p>`
      (`_replaceBrs`), and relative URLs resolve against `<base href>` when the page has one
- [x] `Extraction::Paywall`
- [x] `Extraction::Robots` (fetch through `SafeHTTP`, cache in `Marten.cache` for 24 h)
- [x] Fixtures (synthetic or freely licensed only)

> **Prompt:** Implement Phase 2.1 of docs/PLAN.md. Read AGENTS.md, ADR-0010 and 0012,
> docs/spike-readability.md and docs/spike/own_extractor.cr first. Start from the spike file, keep
> its two deviations, add `<br><br>` to `<p>` and `<base href>`, and write the fixtures before changing the algorithm. Never add real
> articles to the repository. No pipeline or UI yet. Done when `bin/test-all` passes; tick boxes,
> write the gate record, report blockers. Do not commit.

### Phase 2.2: Pipeline, reader states, reading typography

Read first: ADR-0007, 0009, 0012, the design system's typography section.

Gate: `bin/test-all`.
- `spec/apps/extraction/pipeline_spec.cr`: `auto` extracts a summary-only entry and not a full one
  (1,000-character rule); `always` and `never`; robots disallow gives `blocked`; 401, 402 and 403
  give `paywalled`; a JSON-LD paywall gives `paywalled` with no text stored even though the page
  contains the article; under 200 characters gives `failed`; success stores sanitized HTML; two
  users, one fetch; one host at a time in the worker; the worker and the lazy frame claiming one
  entry at once: exactly one extracts, the other shows "Full text is being loaded"; a timeout or
  5xx adds an attempt and sets the retry time (30 min × attempts), the third failure gives
  `failed`; an ingest that changes a qualifying entry's content sets it back to `pending` with 0
  attempts at most once per 24 h, and the old text is shown until the new one is stored.
- `spec/apps/reader/full_text_spec.cr`: "Load full text" (`POST`) extracts and redirects back; the
  lazy frame extracts a pending entry inside the request with a 10 s limit.
- `e2e/fulltext.spec.ts`: a summary-only fixture feed shows the full text after the lazy frame
  loads; each reader state shows its label and the link to the original; the subscription's
  "Full text" setting changes behaviour; reading text is Source Serif 4, at most 710 px wide,
  19.5 px on desktop and 18 px on the phone; axe and screenshots of every reader state.

Gate passed (2026-11-28): `bin/test-all` — SQLite 568 examples (2 min 41 s), PostgreSQL 568 examples (2 min 36 s), Playwright 695 passed (575 SQLite full matrix in 4.9 min + 120 PostgreSQL subset in 1.2 min), 86 skipped (as in 2.1), 0 failed, about 12 min in all. Phase 2.1 had 531 examples per database.
After the review round (same day): `bin/test-all` — SQLite 581 examples (2 min 43 s), PostgreSQL 581 examples (2 min 39 s), Playwright 703 passed (582 SQLite full matrix in 5.0 min + 121 PostgreSQL subset in 1.1 min), 89 skipped (the new focus test without JavaScript), 0 failed.
After the owner's answers (2026-11-29, run 2026-11-30): `bin/test-all` — SQLite 586 examples (2 min 44 s), PostgreSQL 586 examples (2 min 43 s), Playwright 703 passed (582 + 121), 89 skipped, 0 failed.

What was built:
- **Data.** Migration `202611281200001` adds the five `entries` columns and `subscriptions.full_text`
  with database defaults, so existing rows need no backfill, and the index `entries_extraction_idx`
  (`extraction_status`, `extraction_locked_until`, `id`) for the worker's pending query, in its
  order and without a sort.
- **`Extraction::Pipeline`** (`src/apps/extraction/pipeline.cr`). `claim` is ADR-0007's conditional
  update with a 2 min lease in whole milliseconds; every later write filters on that lease, so a
  caller whose claim expired and was taken over writes nothing. The order is: `SafeHTTP.get`, which
  asks robots.txt before every request, the entry URL and each redirect (`before_hop`; the rules are
  cached per origin); the status; the Content-Type (HTML, XHTML or none); `Paywall.declared?`;
  `Readability.extract`; `Sanitizer.clean`, with 200 characters of text left. One deadline covers
  the whole run: 30 s in the worker (`Worker::DEADLINE`), 10 s in the frame and the POST
  (`FullTextHandler::DEADLINE`).
  - Outcomes:
    - 401, 402 or 403, or a paywall declared in JSON-LD, Microdata or RDFa (from 2026-11-29):
      `paywalled`.
    - robots says no to any URL on the way: `blocked`, and that URL is not requested.
    - 429, 5xx, or a `SafeHTTP::Error` that may pass (dns, connect, tls, timeout, protocol; also an
      unreachable robots.txt): a retry after 30 min × attempts, or later when Retry-After says so
      (at most a day); the third one gives `failed`. A timeout inside a reader's request gives the
      claim back without an attempt, for the worker's 30 s.
    - An unexpected exception: logged, and a retry as above.
    - Any other status, a non-HTML page, `extract` nil, under 200 characters after sanitizing, a
      refused sanitize, and the `SafeHTTP::Error` kinds the same request meets again (blocked,
      too-large, bad-url, redirects): `failed`.
  - `paywalled` and `blocked` clear stored text; `failed` keeps text from an earlier extraction and
    leaves the entry `ok`.
- **Ingest.** `Row` measures the text length outside the transaction. `write` reads every
  subscriber's `full_text` (plus `joining: "auto"` for a feed's first subscriber, whose subscription
  is inserted after the entries) and marks a new entry `pending` when `Pipeline.wanted?`: an
  http(s) link, and `always`, or `auto` under 1,000 characters. A changed entry that qualifies goes
  back to `pending` with 0 attempts when `extracted_at` is null or older than 24 h; its lease is
  left alone, so a running extraction keeps its claim.
- **Worker.** After each tick, `extract` takes up to `BATCH` pending entries that someone has a
  `user_entries` row for, the longest waiting first, one host at a time (the tick's host grouping,
  now `by_host`). It claims nothing after one deadline (30 s), so a slow host delays the next tick
  by that much at most, and a host whose page failed for now gets no further request in the pass.
- **Reader.** `Reader::FullText.build` gives the state, label, note, links and body for the page and
  for the frame's own answer. The reader content sits in `<turbo-frame id="full_text_<id>">`; a
  pending entry's frame has `src` and `loading="lazy"`. `GET /entries/<id>/full-text` extracts a
  pending entry (not for a prefetch or the service worker's precache) and answers the frame with
  `Cache-Control: no-store`; without a `Turbo-Frame` header (no JavaScript) it redirects to a local
  `next` instead. `POST` ("Load full text", from `none` or `failed`) sets `pending` and extracts; it
  is throttled at 30 per 10 minutes per user and per address (ADR-0017). The GET is not throttled
  (a lazy frame loads over GET); both extract through `Pipeline.run_for_reader`: at most 4 at once
  per process and one per host, a request waits up to half its 10 s for its turn, then shows the
  entry as being loaded. The state line names the state (`.app-reader-state[data-state]`) and links
  the original in every state. `blocked` reads "Full text could not be loaded" plus "The site does
  not allow loading it automatically." A pending entry that failed for now and waits for its retry
  reads "Full text could not be loaded yet; Hedgerow will try again later", with no frame request
  and no "Check again". After "Load full text" and "Check again" the focus goes to the reader's
  heading. A reader whose own subscription says `never` sees the feed's content as "Feed content",
  with no frame request and with "Load full text", whatever the shared entry holds; the button then
  redirects to the page with `full_text=1`, which shows the stored text (fetched only when there is
  none). Nothing about this is stored per user.
- **Setting.** A "Full text" select on `/feeds/<id>/edit`. Saving a changed value re-checks the
  feed's 50 newest unextracted `none`/`pending` entries against every subscriber's setting
  (`Pipeline.requalify`, marked `ponytail:`).
- **Typography.** `reader.css` holds the `.reader-copy` rules: Source Serif 4, 19.5 px with line
  height 1.76 from 768 px, 18 px below, headings, lists, quotes, figures, code, tables. The text
  stays within `--reader-measure` (710 px).
- **`resanitize`** rewrites `extracted_html` too; text the sanitizer now refuses is dropped and an
  `ok` entry becomes `failed` (a status that changed meanwhile stays).
- **The two 2.1 open questions.**
  - Robots counts at most `MAX_RULES = 2,000` rules and 64 KB of patterns for Hedgerow; more
    disallow everything and are cached like an oversized file. The cache keeps the rules of at most
    500 origins and drops the oldest (`Marten.cache` is a memory store that never evicts).
  - `Fetching::Discovery` parses with `Lexbor::Parser.bounded`. A page the parse refuses skips the
    link and anchor steps, and the well-known paths are still tried.

The specs:
- `spec/apps/extraction/pipeline_spec.cr` (28 examples): every case on the gate list. Also: a
  redirect from `a.test` to a `b.test` path that b's robots.txt closes gives `blocked`; an unreachable
  robots.txt retries without fetching the page; a lost lease writes nothing; `requalify` works both
  ways; the pending query uses the index on both databases (`Dialect.full_scan?` with
  `bound: "extraction_status"`).
- `spec/apps/reader/full_text_spec.cr` (12 examples): the lazy frame, the frame answer, the no-JS
  redirect (and an outside `next` ignored), POST from `none` and `failed` only, 404 for another
  user's entry, every state's label, a server whose robots.txt and page take 6 s each, stopped
  at 10 s and left to the worker, and two subscribers of one feed, `auto` and `never`.
- `spec/apps/extraction/migration_spec.cr`: rolls the feeds app back to `202611251913001`, inserts
  an entry and a subscription with raw SQL, migrates forward and checks the defaults and the index.
- Additions to existing specs: `robots_spec` (2,000 and 2,001 rules, cached), `discovery_spec`
  (hostile page), `resanitize_spec`, `csrf_spec`, `throttle_spec`, `feeds/handlers_spec`,
  `paywall_spec` (Microdata, RDFa, an unrelated itemscope, a page that only mentions the word).
- `e2e/fulltext.spec.ts`: 5 tests × 9 projects (the focus test with JavaScript only). Each test
  subscribes to its own copy of `spec/fixtures/feeds/fulltext.xml`. The setting test goes `auto`,
  `always`, then `never` and "Load full text". Screenshots: `reader-full-text`,
  `-feed-content`, `-paywalled`, `-paywalled-402`, `-failed`, `-blocked`, `-waiting`, `-loading`.

Measured (release, macOS arm64, a scratch bench outside the repository): one `allowed?` call
against star patterns (`/*z<n>`) and a 2,048-character non-ASCII path: **2,000 rules 30.7 ms**,
37,449 rules (what fits in 512 KB) 561.7 ms. Large real sites have hundreds of rules, so 2,000 fails
closed only for files nobody writes by hand.

Proof runs, each with the change turned off and the file restored afterwards:
- `Lexbor.new` instead of `Lexbor::Parser.bounded` in Discovery: the hostile-page example fails.
- No rule cap: both cap examples fail.
- The migration spec checks that the rollback removed the column and the index before it inserts.
- The owner's answers (2026-11-29), with Microdata/RDFa and the `never` view turned off: the
  Microdata, RDFa and itemscope examples and the two-subscriber example fail. The example "a page
  that only mentions the word" passes there too: it guards the new code against false positives.

Fixed on the way: `spec/fixtures/robots.txt` now exists, so the robots example "missing robots.txt
allows" uses `spec/fixtures/feeds` as its root. Each `shell.xml` item is now over 1,000 characters,
so the Stage 1 e2e tests keep the "Feed content" state. Under `HEDGEROW_E2E` the server resolves no
host names: entries of `*.example` feeds become pending now, and their extraction meets a DNS
error at once instead of sending DNS queries (a retry; `failed` after the third, about 90 minutes).

Review (2026-11-28, two reviewers; reports in `tmp/reviews/opus-sol-2.2.md` and
`opus-astra-2.2.md`). Fixed, each with a spec that fails with the fix turned off (one proof run with
all fixes off: 17 failures and 1 error on SQLite; the plan's no-sort check fails on PostgreSQL only,
where SQLite's index already ends in the rowid; the focus test fails in all 7 scripted projects):
- The frame GET was not bounded: the per-process reader limit above.
- The robots cache grew without bound: 64 KB of patterns per origin, 500 origins.
- The worker extracted entries nobody can read (the part of a new feed's first document no
  subscriber got): it now needs a `user_entries` row; a reader who opens one still gets it.
- One slow host held up feed fetching: the extraction pass is time-boxed, and a host that failed for
  now gets no more requests in that pass.
- robots.txt was asked for the entry URL and the final URL only: now before every hop.
- An ingest re-pended an entry already pending and reset its attempts and wait: it leaves those.
- The 200-character rule ran before sanitizing (`<math>` text counted): now after it.
- An unexpected exception left the claim to expire and fetched again every 2 minutes: it counts as
  an attempt.
- `resanitize` could overwrite a status that changed while it ran.
- A reader's 10 s timeout used one of three attempts: it gives the claim back. The waiting state no
  longer offers a request that would only answer the same.
- An address SafeHTTP refuses, a redirect loop, an oversized page and a bad URL were retried for
  90 minutes: `failed` at once. Retry-After is honoured.
- The pending query sorted on PostgreSQL: `id` is in the index.
- After "Load full text" the focus fell to `<body>`; the button now says it is loading
  (`data-turbo-submits-with`, `aria-busy`); the frame uses `request.turbo_frame?`.
- Reader tokens: `--text-reading` and `--font-mono` instead of literals.
- The e2e test now holds the frame request and checks it was made, instead of passing when the
  worker had already extracted.

Rejected:
- A starred row of an unsubscribed feed may still load its full text: the row keeps the entry
  readable, and the POST is throttled and bounded like any other.
- A cross-site GET of the frame URL: it only does what the worker would do for that entry anyway,
  and is bounded; a lazy Turbo frame has to load over GET.
- Microdata paywall markers: `Paywall` is Phase 2.1's, which read JSON-LD only and left Microdata to
  the owner. The owner answered on 2026-11-29: added (below).
- Counting the attempt at claim time against a crash loop: no crash seen; it would need a raw-SQL
  claim and handling for entries stuck at three attempts. The catch-all rescue covers exceptions.
- Unread-only and newest-first selection: an entry someone opened is read, and its frame may still
  need the worker; oldest first keeps due retries fair.
- A cheap text check before the paywall parse: it would open a way around ADR-0012's guard (an
  escaped key) to save one bounded parse.
- An age limit for re-extraction beyond 24 h: that rule is ADR-0007's.

For Stage 3:
- The reader content is the frame `full_text_<id>`; its answer (`GET /entries/<id>/full-text`,
  `Turbo-Frame` header) is that frame alone. Offline reading should store the reader page after
  the frame has loaded, or the frame's answer as well.
- `.app-reader-state[data-state]` carries `none`, `ok`, `pending`, `paywalled`, `failed`, `blocked`.
- A pending entry's reader links "Check again" (`data-turbo-prefetch="false"`), a GET that extracts;
  a waiting one (attempts > 0, retry time ahead) has neither `src` nor the link.
- The precache must keep sending `X-Hedgerow-Precache: 1`: the frame GET then extracts nothing.

For Stage 3 and 4:
- `Entry#reading_html(feed_only)` returns what a reader reads and its source (`full` or `feed`,
  ADR-0021's `reading_source`); `.reader-copy[data-reading-source]` carries it in the page. Offline
  reading and AI features should use it rather than pick a column, with `feed_only` true for a
  reader whose subscription says `never` (`ListPage#feed_only?`).
- `extracted_at` is the time of the last final outcome (also `failed`, `paywalled`, `blocked`), not
  of the stored text.

Open questions for the owner:
- **The reader limit is per process.** With several web processes each has its own 4 slots, and a
  host may see the worker and a reader's request at once.
- **Slow DNS** (since 1.2, Sol L8): a name that takes long to resolve is not cut off by the deadline.
- `extracted_at` is set on every outcome, so a `failed` or `paywalled` entry is not re-extracted on a
  content change within 24 h either.

Answered by the owner (2026-11-29):
- **Microdata paywall markers** (Sol L6): added. A page is paywalled when it declares schema.org
  `isAccessibleForFree` false in JSON-LD, Microdata (`itemprop`, the `content`, a `<link>`'s `href`
  or the text) or RDFa (`property`, with or without a vocabulary prefix), case-insensitive, anywhere
  in the page, from the one bounded parse `Paywall` already did. ADR-0012 carries a "Corrected
  2026-11-29" line naming the three formats.
- **Shared result.** The storage stays shared; the reader honours its own setting. A `never`
  subscriber sees the feed's content, no lazy frame is requested, and "Load full text" shows the
  stored text without fetching again (see Reader above). No per-user extraction state.
- **A failed re-extraction keeps the old text**, and the entry stays "Full text": the stored text is
  still the page's last good version. No UI change.
- **`requalify` covers the 50 newest entries** (the `ponytail:` comment stays); older entries can
  still be loaded with "Load full text".
- **`blocked`** keeps the "could not be loaded" label plus the robots note, which keeps ADR-0012's
  four labels.

- [x] Migration: `entries.extracted_html`, `extraction_status`, `extraction_locked_until`,
      `extraction_attempts`, `extracted_at`; `subscriptions.full_text`
- [x] Ingest marks entries `pending` per ADR-0012 and again on a content change (ADR-0007); the
      worker extracts pending entries with the claim from ADR-0007, and so does the lazy frame
- [x] `/entries/<id>/full-text` (`GET` frame, `POST` load); reader states
- [x] "Full text" select on `/feeds/<id>/edit`
- [x] `reader.css` typography from the design system; `resanitize` covers `extracted_html`

> **Prompt:** Implement Phase 2.2 of docs/PLAN.md. Read AGENTS.md, docs/ARCHITECTURE.md and
> ADR-0007, 0009 and 0012 first. The extraction worker and the lazy frame use the same claim;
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
  deleted when the hash changes. (Changed by the review below: pages and `/img/` are not stored
  until 3.2; offline every navigation gets `/offline`.)

Gate passed (2026-12-02): `bin/test-all` — SQLite 594 examples (2 min 48 s), PostgreSQL 594
examples (2 min 46 s), Playwright 726 passed (599 SQLite full matrix in 5.8 min + 127 PostgreSQL
subset in 1.5 min), 121 skipped (94 + 27: the JavaScript-, phone- and pointer-only skips of
earlier phases, plus `e2e/pwa.spec.ts` outside `desktop-light` and `phone-light`), 0 failed, none flaky.

What was built and decided where ADR-0021 left room:
- `src/apps/pwa/` (app `Pwa`): `ManifestHandler`, `ServiceWorkerHandler`, `OfflineHandler`,
  `Pwa.asset_hash`. `/sw.js` is `src/apps/pwa/sw.js`, embedded at compile time (`read_file`), after
  one line `const CONFIG = {version, assets, offline, precache}`. No template, so no `|safe`.
- **The hash**: the first 16 hex digits of SHA-256 over the asset manifest(s) (`src/manifest.json`
  in the image). Without a manifest (development, test) over the names, sizes and mtimes of the
  files under `src/assets/`, so an edited stylesheet gets a new worker in development too.
- **Caches**: `hedgerow-<hash>-static` (assets, fonts and `/offline`, cache first; at install the
  worker stores `/offline` with the four stylesheets, the two preloaded fonts and the leaf, so
  `/offline` is styled after one online visit), `-images` (`/img/`, newest 400), `-pages`
  (navigations, newest 200). Activation deletes every other cache; `install` calls
  `skipWaiting()`, no `clients.claim()` (the page is controlled after a reload). Eviction is by
  insertion order; a hit does not refresh an entry.
- **Navigations** are requests with `mode: "navigate"` only. A Turbo Drive visit is a `fetch` the
  worker leaves alone; offline it fails and Turbo reloads the page, which is a navigation. So a
  page is cached only when loaded as a whole (load, reload, link without Turbo). Stored: 200,
  `type: basic`, not redirected, `text/html`. After 4 s without an answer the copy is served if
  there is one; otherwise the worker keeps waiting for the network, then serves `/offline` (status
  200, at the URL asked for).
- **Same-origin only**: the worker's `fetch` is bound by the CSP's `connect-src 'self'` (the
  worker script gets the same header). With `ASSETS_URL` on another origin the worker does not
  cache assets and `/offline` is unstyled offline. The CSP is unchanged.
- **Manifest colours**: `theme_color` and `background_color` are the canvas token of the viewer's
  theme (user, else theme cookie; `system` → light); the layout links the manifest with
  `crossorigin="use-credentials"` so the cookie goes along. `name` and `short_name` come from
  `pwa.manifest.name` ("Hedgerow").
- **Icons**: rendered once with `rsvg-convert` 2.62.3 (Homebrew librsvg) into `src/assets/icons/`:
  `icon-192.png`, `icon-512.png` (the leaf on transparent, as in `brand-leaf.svg`),
  `icon-maskable-192.png`, `icon-maskable-512.png` and `apple-touch-icon.png` (180 px; the leaf at
  46 % on the light canvas, inside the maskable safe zone).
- `/offline` uses the auth layout and links "Go to Unread" (`/unread`, whose copy is the likeliest
  to exist); it is in the page walk and in the template security spec.
- The `offline` controller sits on `<body>` in `layouts/base.html` and only registers `/sw.js`.
- `e2e/pwa.spec.ts`, "old caches deleted when the hash changes": a test cannot swap `/sw.js` (the
  browser fetches a worker's script itself; `context.route` does not see it), so the test leaves
  caches of another hash before the page registers the worker and checks that activation deletes
  them. The spec proves the hash follows the manifest's content.

Owner-reported follow-ups (2026-12-02, Android Chrome, installed):
- **Theme switch reloaded the page and closed the drawer.** Cause: the sidebar's theme form was a
  Turbo form post; the answer carries a changed `<meta name="hedgerow-theme" data-turbo-track="reload">`,
  so Turbo loaded the whole page again. Fix: the new `theme` controller (ADR-0002, ADR-0013) on the
  sidebar's form posts in the background (the CSRF header; since the review, `204` answers, see finding 5) and sets `data-theme`,
  the theme-color metas, the tracked meta (so the next visit stays a Turbo visit) and `aria-pressed`;
  the artwork is one `<picture>` whose dark `<source>` `media` follows the theme. Without JavaScript
  and on `/settings`: the form post as before. The manifest's `theme_color`
  follows on its next fetch (it is per user). Test: `e2e/shell.spec.ts` "the sidebar's theme switch
  applies with one click" (no page load, drawer open, focus kept, metas, artwork, reload).
- **A tap beside the open drawer opened the article under it.** Cause: the popover's `::backdrop`
  takes no pointer events (Chromium's UA sheet: `pointer-events: none !important`); light dismiss
  closed the drawer and the click still reached the card. Fix: a transparent
  `<button class="app-sidebar-scrim" popovertarget="sidebar-drawer" popovertargetaction="hide"
  tabindex="-1">` (since the review labelled, finding 10) behind the open drawer in `layouts/app.html` and `page.html`.
  As an invoker it is exempt from light dismiss (a scrim shown only while `:popover-open` vanished
  before a touch's click); its own click closes the drawer, without JavaScript too. Escape and the
  close button are unchanged. Test: `e2e/shell.spec.ts` "below 1200 px a tap beside the open sidebar
  closes it and does nothing else" (tablet with the mouse, phone and no-js-phone with touch).
- Both tests failed on the code before the fix (desktop/tablet/phone for the theme, tablet/phone/
  no-js-phone for the tap).
- Gate after the follow-ups (2026-12-02): `bin/test-all` — SQLite 594, PostgreSQL 594 examples;
  Playwright 731 passed (604 SQLite full matrix + 127 PostgreSQL subset), 127 skipped, 0 failed,
  none flaky.

Review (GPT Sol, `tmp/reviews/sol-3.1.md`) and fixes (2026-12-02). Each finding was checked
against the code; all held. The bullets above on `-images`, `-pages` and navigations describe the
worker as first built; the worker now is as below (ADR-0021 amended).
1. **Fixed** (high): private pages and `/img/` survived sign-out. The worker now stores only
   fingerprinted assets, fonts and `/offline`; navigations are network only (offline: `/offline`),
   `/img/` is not intercepted. Activation deletes the 3.1 worker's `-pages` and `-images` caches
   (the deployed version, so the cleanup runs on update; `skipWaiting()` reaches open tabs at once).
   `POST /sign-out` sends `Clear-Site-Data: "cache", "storage"` (moved forward from 3.2). Checked:
   the 302 to `/sign-in` still works with and without JavaScript; the header clears Cache Storage
   and unregisters the worker (the sign-in page registers it again), cookies stay, so the theme
   cookie survives as ADR-0013 intends. Tests: `e2e/pwa.spec.ts` "after signing out, a private
   page opened before does not open offline" (same context: visit, sign out, offline, reopen),
   "assets come from the cache…; pages and /img/ responses are never stored", the cleanup test
   (seeded `-pages`/`-images` deleted); `spec/apps/accounts/sessions_spec.cr` checks the header.
2. **Skipped** (owner): production serves assets from the app origin. Known for `ASSETS_URL`
   deployments on another origin: the worker caches no assets there and `/offline` is unstyled
   offline.
3. **Partly** (owner): no Turbo-visit caching (3.2). `/offline` no longer promises saved pages
   ("This page could not be loaded. Hedgerow needs a connection…").
4. **Fixed**: a stalled navigation gets `/offline` after 4 s (nothing to wait for). Test: "a
   navigation that stalls gets /offline after 4 s" (`context.route` that never answers).
5. **Fixed**: the background save sends `X-Hedgerow-Background: 1` and gets `204` after the write;
   a redirect (an ended session) is followed to `/sign-in` as a page load; another status reloads
   the page (GET); a network failure changes nothing; the post is never resubmitted. Tests:
   `spec/apps/accounts/settings_spec.cr` (204; signed out → 302 `/sign-in`, nothing written),
   `e2e/shell.spec.ts` "a theme click after the session ended goes to sign-in and applies nothing".
6. **Fixed**: saves are serialized at module level (across controller instances); a click while
   one runs replaces the waiting choice, each save is applied when it answers, so the last choice
   is written and applied last. Test: "…saves one choice at a time, and the last one wins" (Dark
   written first and answered late, Light clicked right after).
7. **Fixed**: the cache version is SHA-256 of `Pwa::BUILD` (UTC compile time; every image build
   compiles the server) and the asset hash, so a template-only deploy gets a new `/offline`.
   Open tabs: `skipWaiting()` stays (needed for finding 1); activation keeps the newest previous
   `-static` cache, and an asset the network no longer has (404 or failure) is served from it, so
   a tab opened before one deploy keeps its asset URLs (a tab across two deploys does not). Tests:
   `service_worker_spec.cr` (version changes with the build alone), the cleanup test (old asset
   served from the kept cache). Not tested: a real worker update with a controlled tab (a test
   cannot swap `/sw.js`).
8. **Fixed**: cleanup deletes only `hedgerow-<16 hex>-static|images|pages`; `/offline` is read
   from the current static cache. Test: an unrelated `another-tool` cache survives.
9. **Fixed**: the manifest is `Cache-Control: private, no-store` (`manifest_spec.cr`). Chrome may
   still update an installed WebAPK's colours on its own schedule.
10. **Fixed**: the scrim has `aria-label` "Close the sidebar" and no `aria-hidden` (still
   `tabindex="-1"`). The tap test watches for any entry request and, with JavaScript, records the
   tap's click and expects it on the scrim (no fixed wait), and checks focus is not left on the
   vanished scrim.
11. **Fixed**: `bin/e2e-server` also rebuilds when `src/apps/pwa/sw.js` is newer.
- Every behaviour test above failed on the code before the fix (run 2026-12-02 against the old
  `sw.js`, theme controller, handlers and layouts; desktop-light, tablet-light, phone-light), except
  the rebuild check, which has no test.
- Gate after the review fixes (2026-12-02): `bin/test-all` — SQLite 596, PostgreSQL 596 examples;
  Playwright 753 passed (622 SQLite full matrix + 131 PostgreSQL subset), 149 skipped, 0 failed.
  Two earlier runs failed and are not counted: one under machine load (load average above 60 on 8
  cores; sign-up POSTs stalled; `accounts.spec.ts` passed alone once load dropped), and one on
  `e2e/reading.spec.ts:36` (focus on `#reader-star` after the keyboard unstar). That test also fails
  alone, 1 in 8 runs with the pre-review worker and 3 in 8 with the new one, in code this round does
  not touch: an existing flake, left as is.

Owner-reported follow-ups (2026-12-03, Android Chrome):
- **Starring mid-article jumped to the top.** Cause: `<turbo-frame id="article_reader" autoscroll
  data-autoscroll-block="start">` scrolls the frame's first child into view on every render, so
  also on the star form's answer (Turbo honours `autoscroll` on the frame and on the answer's copy).
  Restoring the focus to the re-rendered control could scroll as well. Fix (`list-state`): a form
  in `.app-reader-actions` (star, mark read) renders in place: `beforeRender` drops `autoscroll`
  from both frames for that render only, and the same control is focused with `preventScroll`.
  Cards, previous/next and "Load full text" still open at the top. Without JavaScript the answer
  is a new page at the top; an anchor in `next` would scroll to the toolbar, not back to the place
  read, so it is left so (ADR-0003 amended). Test: `e2e/reading.spec.ts` "star keeps the reader
  where it is scrolled to" (the phone taps the sticky button, the others press `s`; `j` then opens
  at the top).
- **Heading permalinks showed their URL.** Cause: `Fetching::Sanitizer`'s pass 2 gave every empty
  link its `href` as text, meant for the link an embed becomes. A permalink like
  `<a href="#its-all-about-ego" aria-label="…"><svg …></svg></a>` (Gatsby) loses its `svg`
  (extraction strips it, and so does the sanitizer), so the resolved URL became visible text. Not
  the feed, the extraction port or the image rewrite. Fix: Pass1 marks the embed link; pass 2
  removes other links with nothing to show; Pass1 drops `aria-hidden="true"` links with content
  ("#" permalinks); a heading's link whose text is its own URL with a fragment goes too, so
  `bin/manage resanitize` repairs full text stored before (ADR-0010 amended). Normal, footnote,
  image and bare-URL links stay. Tests: `sanitizer_spec.cr` (three cases), `readability_spec.cr`
  with the synthetic fixture `spec/fixtures/extraction/heading-permalinks/`. After deploying, run
  `bin/manage resanitize` once for the stored text.
- **Starred cards in the lists.** Outside Starred a card carries a small filled star in the accent
  colour before the source, with the visually hidden text "Starred"/"Gemerkt"; read from the list's
  own rows (`user_entries.starred`), no query more. Rendered `hidden` when not starred, so
  `list-state` shows or hides the open article's marker after the reader renders (the list is not
  reloaded, ADR-0003); a reload or Back renders it on the server (no-store). Tests: `lists_spec.cr`
  "marks starred cards in every list but Starred", `e2e/reading.spec.ts` "a starred card shows a
  star in the list" (every project, no-JS too).
- Every new test failed on the code before the fix (the specs against the old sanitizer and
  templates; the e2e tests against the old controller on desktop-light and phone-light).
- `e2e/reading.spec.ts:36` (focus after the keyboard unstar) passed 45 of 45 runs alone with the
  change and 45 of 45 without it, so this round neither explains nor shows a fix of it; the change
  only adds `preventScroll` to that focus call.
- Gate after the follow-ups (2026-12-03): `bin/test-all` — SQLite 601, PostgreSQL 601 examples;
  Playwright 772 passed (638 SQLite full matrix + 134 PostgreSQL subset), 152 skipped, 0 failed,
  none flaky. One earlier run failed on PostgreSQL in `pipeline_spec.cr:418` (the claim's plan
  showed a sort; the planner's choice on a small table), which this round does not touch; it passed
  3 of 3 alone and in the counted run.

For Phase 3.2:
- Page and `/img/` caching come back only with the account boundary; `Clear-Site-Data` on
  sign-out is done.
- `/offline` is stored at install with that moment's theme and locale.
- Pages opened by Turbo visits are not cached; the precache of entries is 3.2's.
- The worker answers no frame request (`Turbo-Frame`, `full_text_<id>`) and no POST.

- [x] `/manifest.webmanifest`, icons rendered once from `brand-leaf.svg` and committed,
      `apple-touch-icon`
- [x] `/sw.js` (plain JavaScript, rules from ADR-0021), `/offline`
- [x] Registration in the Stimulus `offline` controller; ADR-0002's controller list already names it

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
  survives a reload; at most 200 entry pages are kept; a replay after a sign-out and sign-in
  succeeds with the new page's CSRF token, and a replay that gets 403 keeps the queue; account
  switch: user A caches entries and
  stars one offline, signs out, user B signs in on the same browser context and goes offline, and
  B sees none of A's entries, while A's queued star is never applied to B; the same when A's
  session expires instead of signing out.
- `spec/apps/accounts/sessions_spec.cr`: the sign-out response has
  `Clear-Site-Data: "cache", "storage"`.

- [ ] Precache in the service worker on a message from the `offline` controller
- [ ] IndexedDB queue and replay (online event, page load, Background Sync where present); the
      page hands the current CSRF token to the service worker for each replay (ADR-0021)
- [ ] Offline banner and saved-article count (in the sidebar footer)
- [ ] Account boundary: `data-user-id`, wipe on user change before replay, `Clear-Site-Data` on
      sign-out, reusing the header from account deletion (Phase 1.1) (ADR-0021 "Accounts on one
      device"; the sign-out header and its spec were done in the 3.1 review)

> **Prompt:** Implement Phase 3.2 of docs/PLAN.md. Read AGENTS.md and ADR-0003 and 0021 first.
> The server stays the source of truth: offline changes are replayed through the same POST routes,
> with the CSRF header. Done when `bin/test-all` passes; tick boxes, write the gate record, report
> blockers. Do not commit.

### Phase 3.3: Reading position and touch

Read first: ADR-0021, 0017.

Gate: `bin/test-all`.
- `spec/apps/reader/position_spec.cr`: `POST /entries/<id>/position` stores anchor, source and
  progress, rejects out-of-range values and an unknown source, needs CSRF, answers 404 for another
  user's entry; a write with an older `at` than the stored one is dropped; an `at` far in the
  future is stored as the server's time.
- `e2e/position.spec.ts`: scroll an entry to about 40 % on the phone project, open it in a desktop
  context of the same user: the same block is at the top and "Continued at 40 %" is announced;
  `<progress>` shows the value in the card; a position stored on the feed content and opened on
  the full text lands at the same progress fraction.
- `e2e/touch.spec.ts` (phone): a horizontal swipe of 80 px or more follows the reader's next link
  (from Phase 1.4), the other direction the previous one, and at the end of the list nothing
  happens; a
  vertical swipe, a short one and one starting within 24 px of the edge do nothing; the toolbar
  hides on scrolling down and returns on scrolling up; with `prefers-reduced-motion` nothing
  animates.

- [ ] Migration: `user_entries.reading_anchor`, `reading_source`, `reading_progress`,
      `position_updated_at`
- [ ] Position handler; Stimulus `reading-position` (with toolbar hiding) and `swipe` controllers
- [ ] `data-reading-anchor` and `data-reading-source` rendered by the server (ADR-0021); live
      region

> **Prompt:** Implement Phase 3.3 of docs/PLAN.md. Read AGENTS.md and ADR-0017 and 0021 first.
> Positions are block indexes, not pixels. Use `fetch` with `keepalive` and the CSRF header,
> never `sendBeacon`. Done when `bin/test-all` passes; tick boxes, write the gate record, report
> blockers. Do not commit.

### Phase 3.4: Device verification and iOS documentation

Read first: ADR-0020, 0021.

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
  with the one message from ADR-0022; a redirect is not followed; a provider host or address listed
  in `HEDGEROW_ALLOWED_PRIVATE_NETWORKS` is still refused; the 60 s deadline holds.
- `spec/apps/ai/clients_spec.cr`: both adapters build the request pinned in ADR-0022 §10 (no
  `temperature`, `top_p`, `top_k`, thinking, tools or beta headers), parse text and usage, map
  each error class; `/models` lists models.
- `spec/apps/ai/feature_switch_spec.cr`: `HEDGEROW_AI=disabled` hides the section and every `/ai/*`
  route answers 404; `bin/manage ai_forget_keys` deletes all keys.
- `e2e/ai-settings.spec.ts`: choose a preset, save a key, the field is empty afterwards and shows
  "A key is saved"; "Test connection" lists the fake provider's models; remove the key; axe and
  screenshots.

- [ ] Check every row of ADR-0022 §10 against each provider's current API documentation (OpenAI,
      Mistral, Anthropic), record the response fixtures, and update §10 where it differs; stop and
      report if a difference touches §1–§9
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
  refusal show their messages; the 61st button request in an hour and a reached monthly cap are
  refused.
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
filters; the 201st entry of a day is skipped and counted (`HEDGEROW_AI_FILTER_ENTRIES_PER_DAY`);
filter requests do not count against the 60 button requests per hour, and a filter run after 60
button requests still classifies; undo reverses the action; runs older than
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
