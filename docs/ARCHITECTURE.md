# Hedgerow architecture

Hedgerow is a self-hosted, multi-user RSS reader: one Crystal binary built with Marten, server-rendered
HTML improved by Turbo and Stimulus, SQLite or PostgreSQL, no other service. Decisions live in
[`docs/adr/`](adr/); this file shows how the pieces fit and holds the data model.

## Runtime

```
 Browser / installed PWA
   │  HTML over HTTP (Turbo Drive + Frames), forms, /img/ proxy, service worker (Stage 3)
   ▼
 TLS proxy: Caddy from deploy/compose.yml, Meridian's Caddy, or the operator's own (ADR-0024)
   │  X-Forwarded-For / -Proto, believed only from HEDGEROW_TRUSTED_PROXIES (ADR-0017)
   ▼
 bin/server ─ Marten handlers ─ templates ─ Stimulus controllers (assets)
   │   │                                  
   │   └─ HEDGEROW_WORKER=inline: worker loop in a fiber of the same process
   │
   │      bin/manage worker   (HEDGEROW_WORKER=external, its own container/role)
   │        ├─ every 10 s: claim due feeds → SafeHTTP → FeedParser → Sanitizer → Ingest
   │        ├─ then, for at most 30 s: claim pending entries → robots.txt + SafeHTTP → Readability → Sanitizer (S2)
   │        └─ daily: Maintenance::Cleanup (retention, sessions, SQLite space; ADR-0025)
   ▼
 Database: SQLite file in /app/data (WAL)  or  PostgreSQL
```

- **One image, two commands.** `bin/server` serves HTTP. `bin/manage` runs migrations, the worker,
  `create_admin`, `set_password`, `lucide sync`, `resanitize`, `vacuum`. Both read the same
  environment variables (ADR-0016).
- **HTTPS by default** (ADR-0024): production refuses plain HTTP unless `HEDGEROW_INSECURE_HTTP`
  is set; development and test are always plain HTTP.
- **Sessions** live in the database (ADR-0023).
- **No queue service.** The schedule is the `feeds` table; work is claimed with a conditional
  `UPDATE` (ADR-0007).
- **Outbound traffic** goes only through `Fetching::SafeHTTP` (ADR-0009): feed fetches, discovery,
  article pages (Stage 2), images for `/img/` (ADR-0011), AI providers (Stage 4, ADR-0022).

## Request flow: opening an article

1. The user clicks a card in `/unread`. The link points to `/unread/entries/812` with
   `data-turbo-frame="article_reader"` and `data-turbo-action="advance"`.
2. `Reader::EntryHandler` loads the `user_entries` row for `request.user` and entry 812 (404 if there
   is none, or if a feed or folder scope does not contain it), marks it read unless the request is a
   prefetch or precache, and renders the **full page**: sidebar, the `/unread` list (its rows **or
   entry 812**, so the open card stays listed) with card 812 `aria-current="true"`, the reader with
   the entry and its previous/next links.
3. Turbo swaps only `article_reader` and pushes the URL. The `list-state` controller moves
   `aria-current`, dims the card as read, sets `data-mobile-view="reader"` and reloads the
   `sidebar` frame for new counts.
4. Reload, a shared link or the phone's back button work the same way, because step 2 renders
   everything on the server (ADR-0003).

## Request flow: a feed fetch

1. The worker selects due, unlocked feeds and claims each right before its fetch with
   `UPDATE feeds SET locked_until = now+5min WHERE id = ? AND active AND next_fetch_at <= now AND
   locked_until <= now` (ADR-0007).
2. `SafeHTTP` fetches with `If-None-Match` / `If-Modified-Since` and a 30 s deadline, checking
   every resolved address and every redirect. No transaction is open meanwhile (ADR-0005).
3. 304: schedule the next fetch. 200: `FeedParser` (at most 200 items, ADR-0025) → for each item,
   `Sanitizer.clean` → `Feeds::Ingest` inserts or updates the entry and, for a new entry, one
   `user_entries` row per subscriber; it sets `last_seen_at` on every entry in the document and
   `feeds.last_parsed_at`.
4. Failure: `failure_count + 1`, back-off per ADR-0008; 410 deactivates the feed.
5. `locked_until` back to 1970.

## Project layout

```
config/settings/{base,development,test,production}.cr   settings from ENV (ADR-0016)
config/routes.cr
src/project.cr, src/server.cr, manage.cr
src/apps/
  accounts/     users, sessions (SessionStore), invitations, sign-in/up/out, settings, admin pages,
                DeleteUser, ClientIP, RequireSignIn, create_admin and set_password commands
  feeds/        feeds, entries, subscriptions, folders, user_entries; FeedURL; Ingest; OPML; sidebar
  maintenance/  Cleanup (retention, expired sessions and invitations, SQLite space), vacuum command
  fetching/     SafeHTTP, FeedParser, Discovery, Sanitizer, Worker (loop, claim, back-off)
  reader/       list and entry handlers, reader partials, ImageProxyHandler
  extraction/   (Stage 2) Readability port, pipeline, robots.txt cache
  pwa/          (Stage 3) manifest, service worker route, offline page, position handler
  ai/           (Stage 4) providers, clients, results, filters
src/db/dialect.cr     the only backend-specific SQL (ADR-0005); SQLite PRAGMAs (ADR-0025)
src/assets/
  css/          tokens.css, layout.css, components.css, reader.css (cascade layers, ADR-0002)
  js/controllers/  list_state, keyboard, modal, dropzone (Stage 1); offline, reading_position, swipe (Stage 3), theme
  js/vendor/    turbo, stimulus (pinned in the importmap)
  fonts/        Inter, Fraunces, Source Serif 4 (WOFF2 + OFL.txt)
  illustrations/  from docs/design-system/illustrations
src/locales/{en,de}.yml
src/templates/    layouts/app.html (lists), page.html (other pages, with the sidebar), modal.html, auth.html
spec/             crystal specs, spec/fixtures/ (feeds, pages, opml, xss corpus)
e2e/              Playwright (ADR-0020)
bin/              dev, setup, test-all, e2e-server, fixture-server, smoke-container
compose.yml       development only: PostgreSQL 18 on 5434 (ADR-0024)
deploy/compose.yml  self-hosting: Caddy with automatic HTTPS, Hedgerow, PostgreSQL (ADR-0016)
.meridian/        deploy.example.yml, deploy.postgres.example.yml
```

Templates of an app live in that app's `templates/` folder, named like the design system's
suggestion: `reader/_list.html` (frame `article_list`), `reader/_card.html`,
`reader/_reader.html` (frame `article_reader`), `feeds/_sidebar.html` (frame `sidebar`).

## Routes

Every route except `/health`, `/sign-in`, `/sign-up`, assets, `/manifest.webmanifest`, `/sw.js` and
`/offline` needs a signed-in user. `<id>` in `/feeds/<id>` is a subscription id.

| Route | Methods | Phase |
| --- | --- | --- |
| `/health` | GET | 1.0 |
| `/sign-in`, `/sign-up` (`?invite=`; closed until an admin exists, ADR-0004) | GET, POST | 1.1 |
| `/sign-out` | POST | 1.1 |
| `/settings` | GET | 1.1 |
| `/settings/theme`, `/settings/locale`, `/settings/time-zone`, `/settings/password` | POST | 1.1 |
| `/settings/shortcuts` (`shortcuts=1` or absent) | POST | 1.5 |
| `/settings/delete-account` | POST | 1.1 |
| `/admin/users`, `/admin/invitations` | GET (invitations also POST) | 1.1 |
| `/admin/users/<id>/admin`, `/admin/users/<id>/delete`, `/admin/invitations/<id>/revoke` | POST | 1.1 |
| `/img/<sig>/<b64url>` | GET | 1.2 |
| `/feeds/new`, `/folders/new` | GET, POST | 1.3 |
| `/feeds/<id>/edit`, `/folders/<id>/edit` | GET, POST | 1.3 |
| `/feeds/<id>/refresh` (also reactivates a gone feed, ADR-0008), `/feeds/<id>/unsubscribe`, `/folders/<id>/delete` | POST | 1.3 |
| `/opml` (page), `/opml/export` | GET | 1.3 |
| `/opml/import` | POST | 1.3 |
| `/` | GET, redirects to `/unread` | 1.4 |
| `/unread`, `/starred`, `/today`, `/all`, `/feeds/<id>`, `/folders/<id>` | GET (`?before=<unix>,<id>`, `?show=all`, `?current=`) | 1.4 |
| `<scope>/entries/<entry_id>` | GET, marks read (ADR-0003); 404 outside a feed or folder scope | 1.4 |
| `/sidebar` | GET (frame) | 1.4 |
| `/entries/<id>/star`, `/unstar`, `/read`, `/unread` (`next=`, a local path to go back to) | POST | 1.5 |
| `<scope>/mark-read` (`up_to=`, `next=`; for `/feeds/<id>` and `/folders/<id>` too) | POST | 1.5 |
| `/folders/<id>/toggle` (`collapsed=1\|0`, `next=`) | POST | 1.5 |
| `/entries/<id>/full-text` | GET (frame), POST (throttled, ADR-0017) | 2.2 |
| `/manifest.webmanifest`, `/sw.js`, `/offline` | GET | 3.1 |
| `/entries/<id>/position` (`anchor`, `source`, `progress`, `at`) | POST | 3.3 |
| `/settings/ai`, `/settings/ai/test`, `/settings/ai/remove` | POST | 4.1 |
| `/entries/<id>/ai/summary`, `/entries/<id>/ai/translation` | POST | 4.2 |
| `/entries/<id>/ai/ask`, `/entries/<id>/ai/clear` | POST | 4.3 |
| `/settings/filters`, `/settings/filters/activity` | GET, POST | 4.4 |

## Data model

Integer primary keys everywhere, never reused: `AUTOINCREMENT` on SQLite (ADR-0005, ADR-0018).
Timestamps are UTC. Every foreign key to a user cascades on delete. Columns marked **S2/S3/S4** are
added by that stage's migrations, not before. What is deleted when: ADR-0025.

### `users` (marten-auth's `MartenAuth::User` plus)
| Column | Type | Notes |
| --- | --- | --- |
| `email`, `password` | from marten-auth | e-mail stored lower-cased, unique |
| `admin` | bool, default false | set only by `create_admin` or another admin (ADR-0004) |
| `theme` | string(8), default `system` | `system` / `light` / `dark` (ADR-0013) |
| `locale` | string(5), null | null = browser (ADR-0014) |
| `time_zone` | string(64) | IANA name; new accounts get `HEDGEROW_DEFAULT_TIME_ZONE` (ADR-0026) |
| `keyboard_shortcuts` | bool, default true | single-key shortcuts on or off (ADR-0002, WCAG 2.1.4) |
| `created_at`, `updated_at` | | |

### `sessions` (ADR-0023)
| Column | Type | Notes |
| --- | --- | --- |
| `key_digest` | string(64), unique | SHA-256 of the cookie value; the value itself is never stored |
| `user_id` | → users, null, cascade | null until sign-in; indexed for "end all other sessions" |
| `data` | text | Marten's serialized session data |
| `expires_at` | time, indexed | 30 days, sliding, written at most once a day |
| `created_at`, `updated_at` | | |

### `invitations`
| Column | Type | Notes |
| --- | --- | --- |
| `token_digest` | string(64), unique | SHA-256 of the token |
| `created_by_id` | → users, cascade | |
| `used_by_id` | → users, null, set null on delete | |
| `expires_at`, `used_at` | time, `used_at` null | |
| `created_at` | | |

### `feeds` (shared)
| Column | Type | Notes |
| --- | --- | --- |
| `url` | string(2048) | normalized (ADR-0027); updated on permanent redirects (ADR-0008) |
| `url_key` | string(2048), unique | `url` without scheme and one trailing `/`; every lookup uses it (ADR-0027) |
| `site_url` | string(2048), null | |
| `title` | string(255) | from the feed; before the first fetch from OPML or the host (ADR-0027) |
| `language` | string(16), null | from the feed, used as `lang` in the reader |
| `etag`, `last_modified` | string(255), null | conditional GET |
| `active` | bool, default true | false after 410; "Try again" or a new subscription reactivates (ADR-0008) |
| `next_fetch_at` | time, indexed with `active` | |
| `locked_until` | time, default 1970-01-01 | claim (ADR-0007) |
| `failure_count` | int, default 0 | |
| `last_error` | string(32), null | `dns`, `timeout`, `gone`, `not-a-feed`, … |
| `last_fetched_at`, `last_success_at` | time, null | |
| `last_parsed_at` | time, null | last 200 response that parsed; retention compares `entries.last_seen_at` with it (ADR-0025) |
| `created_at`, `updated_at` | | |

### `entries` (shared)
| Column | Type | Notes |
| --- | --- | --- |
| `feed_id` | → feeds, cascade | |
| `guid` | string(512) | unique with `feed_id`; longer ids stored as `sha256:<hex>` (ADR-0006) |
| `url` | string(2048), null | |
| `title` | string(1000) | plain text |
| `author` | string(255), null | |
| `content_html` | text, null | **sanitized** feed content (ADR-0010) |
| `summary_text` | string(400) | plain text for cards |
| `image_url` | string(2048), null | original URL; rendered through `/img/` |
| `content_hash` | string(64) | detects updated items |
| `published_at` | time, indexed | whole seconds; set at insert, never changed (ADR-0006) |
| `last_seen_at` | time | last time the item was in a parsed document (ADR-0025) |
| `extracted_html` | text, null | **S2**, sanitized |
| `extraction_status` | string(16), default `none` | **S2**: `none`, `pending`, `ok`, `failed`, `paywalled`, `blocked`; indexed with `extraction_locked_until` and `id` (the worker's pending query, in its order) |
| `extraction_locked_until` | time, default 1970-01-01 | **S2**: claim and "not before" for retries (ADR-0007) |
| `extraction_attempts` | int, default 0 | **S2**: failed attempts; the third sets `failed` |
| `extracted_at` | time, null | **S2**; re-extraction at most once per 24 h |
| `created_at`, `updated_at` | | |

### `folders`
`user_id` (→ users), `name` string(100) (unique with `user_id`), `position` int, `collapsed` bool
(default false; the sidebar renders the folder closed, 1.5), timestamps. Flat, one level (ADR-0018).

### `subscriptions`
| Column | Type | Notes |
| --- | --- | --- |
| `user_id` | → users | unique with `feed_id` |
| `feed_id` | → feeds | |
| `folder_id` | → folders, null, set null on delete | |
| `title` | string(255), null | user's own name for the feed |
| `full_text` | string(8), default `auto` | **S2**: `auto` / `always` / `never` (ADR-0012) |
| `created_at`, `updated_at` | | |

### `user_entries` (per user and entry, ADR-0006)
| Column | Type | Notes |
| --- | --- | --- |
| `user_id` | → users | unique with `entry_id` |
| `entry_id` | → entries, cascade | |
| `feed_id` | → feeds | copy of `entries.feed_id`, written only by `Feeds::Ingest` |
| `published_at` | time | copy of `entries.published_at` |
| `read` | bool, default false | |
| `starred` | bool, default false | |
| `starred_at` | time, null | |
| `reading_anchor` | int, default 0 | **S3** (ADR-0021) |
| `reading_source` | string(4), default `feed` | **S3**: `feed` / `full`, which content the anchor counts |
| `reading_progress` | int, default 0 | **S3**, 0–1000 |
| `position_updated_at` | time, null | **S3**: client time of the stored position; older writes are dropped |
| `created_at`, `updated_at` | | `updated_at` changes on every state change (ADR-0018) |

Indexes: (`user_id`, `read`, `published_at`), (`user_id`, `starred`, `published_at`),
(`user_id`, `feed_id`, `published_at`), (`user_id`, `updated_at`), (`user_id`, `published_at`, `id`)
for All and Today, (`user_id`, `read`, `feed_id`) so the sidebar counts read the index alone.
`spec/apps/reader/lists_spec.cr` checks the plan of every list query on both databases: an index
bounded by the user, and by the cursor where there is one.

Typical queries, all on `user_entries` filtered by `user_id`:
- Unread list: `read = false ORDER BY published_at DESC, id DESC`, cursor `before=<unix seconds>,<id>`
  = `published_at < t OR (published_at = t AND id < i)`, written as the row-value comparison
  `(published_at, id) < (t, i)` (`Reader::Queries`): with the OR, both databases walked the user's
  rows down to the cursor. On an entry URL the open row (or `current=`) is
  read by itself and merged into the page when it sorts onto it, so the list query keeps its index.
- Folder list: `feed_id IN (<feed_ids of the folder's subscriptions>)`.
- Sidebar counts: `SELECT feed_id, COUNT(*) … WHERE user_id = ? AND read = false GROUP BY feed_id`.
- Today: `published_at >= <start of today in users.time_zone, as UTC>` (ADR-0026).
- Mark all read: `UPDATE … SET read = true, updated_at = now WHERE user_id = ? AND read = false AND
  id <= <up_to> AND <scope>` (ADR-0028).
- Retention: `DELETE … WHERE user_id = ? AND starred = false AND read = ? AND updated_at < ?` in
  batches of 1,000 (ADR-0025).

### Stage 4 tables (ADR-0022)
`ai_providers`, `ai_results`, `ai_messages`, `ai_usage_days`, `smart_filters`, `smart_filter_runs`.
Columns are listed in ADR-0022 §9. They reference only `users`, `entries`, `folders` and
`subscriptions`.

### What Stages 1–3 must keep so Stage 4 (and a sync API) fit without rework
- Content is stored sanitized and per entry, so AI input is derived from it, never fetched again.
- Every per-user row has `user_id` with cascading delete, so deleting a user removes AI data too.
- Read and star changes go through one model method (`UserEntry#mark_read!`, `#star!`, …) that
  touches `updated_at`; smart filters and a sync API call the same methods.
- Secrets that must be decrypted later are derived from `HEDGEROW_SECRET_KEY` with a purpose string
  (`hedgerow/image-proxy/v1`, later `hedgerow/ai-keys/v1`), never by using the raw key twice.
- `SafeHTTP` options (deadline, `https_only`, `allow_private`) are passed per call, so Stage 4 can
  force HTTPS-only and public-only without changing feed fetching.

## Front end

- Shell markup follows `docs/design-system/demo.html` with the class prefix `app-` instead of
  `forage-`, three scroll columns at 1200 px and above, list plus reader from 768 px with the
  sidebar as a `popover` drawer that slides in, one view below 768 px with bottom navigation in
  lists only. The bottom navigation holds the four lists; the sidebar opens from the list header.
- Every signed-in page sits in the shell: settings, admin and the feed and folder forms render
  `layouts/page.html` (sidebar plus one column) through `Feeds::SidebarPage`.
- Frames: `sidebar` (lazy reload after state changes), `article_list` (the list and its
  pagination frames), `article_reader`, `modal`. The sidebar's "Add a feed", "New folder" and
  "Import OPML" links target `modal`; for a request with `Turbo-Frame: modal` the same handlers
  render `layouts/modal.html`, a `<dialog>`. Errors, the feed choice and the OPML report come back
  into the dialog; a redirect becomes a page visit. Without JavaScript the links open the pages.
  OPML export is on `/settings` (ADR-0029), not on the import page.
- Theme: rendered on the server from `users.theme`; signed-out pages read the `hedgerow_theme`
  cookie (ADR-0013). No theme script at load; the sidebar's switch applies in place with the
  `theme` controller.
- Stimulus controllers, Stage 1: `list-state` (selection, read styling, mobile view, sidebar reload, list scroll
  position after Turbo updates, focus back on the same control by id after a frame renders, the
  reader's error line when a form gets no answer or an answer that is no page), `keyboard` (`j`/`k` next/previous, `s` star, `m` toggle read,
  `o` open original, `?` help dialog; each key clicks the control the server rendered, ignored
  while typing or with a dialog or popover open; attached only while `users.keyboard_shortcuts`
  is on, and Settings lists the keys), `modal` (shows the `modal` frame's dialog, follows a
  redirect and focuses the new page's `h1`), `dropzone` (OPML drop box: drag highlight, import on choosing a file).
- Reading actions (1.5) are forms that post and redirect back to `next`. The star and read forms
  post inside `article_reader`, so with JavaScript only the reader changes (and `list-state` reloads
  the sidebar); "Mark unread" targets `_top` and ends on the list. Unstarred in Starred, the entry
  stays open and its card is hidden until it is starred again (`Scope#keeps?`: the card renders
  with `hidden` and the reader with `data-unlisted`, which `list-state` follows); Starred's empty
  state renders with the cards and shows while none is visible. "Mark all read" is a button in
  the list header that opens a `popover` confirmation with the form (`up_to` = the largest
  `user_entries.id` of the list at render, ADR-0028). Ids the keyboard and focus rely on:
  `#reader-star`, `#reader-read`, `#reader-prev`, `#reader-next`, `#reader-original`,
  `#reader-title`, `#folder-toggle-<id>`. The previous/next links show on the phone only; beside
  the list, `j`/`k` still click them.
- `list-state` and the reader frame (Phase 1.5 review):
  - The reader shows the article it went to last. Each visit of `article_reader` (a card, the
    previous/next or back link; `turbo:before-fetch-request` on the frame itself) records its
    entry; a form's answer for another entry (`data-entry` on `.app-reader-inner`), such as a star
    answer that arrives after `j`, is not rendered (`turbo:before-frame-render`'s `render` becomes a
    no-op). Its change still counts: the sidebar reloads. Until `list-state` has seen a reader visit
    (the controllers are imported after the page loads, so a first click can come earlier), every
    answer renders.
  - After a reader visit, the lazy pages not loaded yet get the open entry as `current=` (a busy
    one is switched to eager loading, or Turbo 8 finishes the old URL), and the "Mark all read"
    form's `next` becomes the reader's URL: what the server would render for that URL.
  - Focus: when the frame re-rendered under the focus, or the focus is on a pane the phone hid,
    it goes to the same control by id, else to the article's heading (an entry opened) or the
    card of the article that was open (back to the list, remembered when the visit starts), else
    the frame's heading. A card's focus counts as the reader's when the reader renders: the phone
    hides the list, and the browser may drop the focus to `<body>` before the frame loads (a sidebar
    reload in between syncs to the new URL). A form that
    leads to another page (`data-turbo-frame="_top"` or outside the frames: Mark unread, Mark all
    read) focuses the new page's `h1` on `turbo:load`, as `modal` does.
  - An unhandled `AbortError` is dropped only within a second after a reader request was
    cancelled (Turbo 8.0.23's re-read, docs/upstream/turbo-frame-advance-abort.md); any other is
    reported.
- Icon buttons in the list header and the reader toolbar show their `aria-label` as a CSS tooltip
  (`::after`, on hover with a pointer and on keyboard focus), with the key from `data-key` while
  the `keyboard` controller runs (`data-keyboard` on `.app-app`).
- Pagination: a page with `PAGE_SIZE` rows ends in `<turbo-frame id="list-after-<id>"
  loading="lazy" src="…?before=…">` around a "Load more" link; the next page answers inside a frame
  of that id, so frames nest page by page. `show=all` and `current=` are carried. The page query
  reads one row more than it shows, so "Load more" appears only when there is more; a cursor past
  the end answers an empty state with a link back to the list's start. The frame is a block
  (once loaded it holds the cards); only its link is centred.
- Admin tables on phones (below 768 px): each row is a card, each cell under its column's name
  (`data-label`, generated with an empty alternative text); the table keeps explicit ARIA roles.
- Folder toggle: a form button (`aria-expanded`, `aria-controls`) posting the target state to
  `/folders/<id>/toggle` inside the `sidebar` frame; the feeds below are `hidden` when collapsed.
- No inline scripts, no inline styles, no inline event handlers (ADR-0017).
