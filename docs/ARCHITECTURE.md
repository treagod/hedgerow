# Hedgerow architecture

Hedgerow is a self-hosted, multi-user RSS reader: one Crystal binary built with Marten, server-rendered
HTML improved by Turbo and Stimulus, SQLite or PostgreSQL, no other service. Decisions live in
[`docs/adr/`](adr/); this file shows how the pieces fit and holds the data model.

## Runtime

```
 Browser / installed PWA
   │  HTML over HTTP (Turbo Drive + Frames), forms, /img/ proxy, service worker (Stage 3)
   ▼
 Reverse proxy (Caddy via Meridian, or anything with TLS)
   │  X-Forwarded-For / -Proto
   ▼
 bin/server ─ Marten handlers ─ templates ─ Stimulus controllers (assets)
   │   │                                  
   │   └─ HEDGEROW_WORKER=inline: worker loop in a fiber of the same process
   │
   │      bin/manage worker   (HEDGEROW_WORKER=external, its own container/role)
   │        └─ every 10 s: claim due feeds → SafeHTTP → FeedParser → Sanitizer → Ingest
   ▼
 Database: SQLite file in /app/data (WAL)  or  PostgreSQL
```

- **One image, two commands.** `bin/server` serves HTTP. `bin/manage` runs migrations, the worker,
  `set_password`, `lucide sync`, `resanitize`. Both read the same environment variables (ADR-0016).
- **No queue service.** The schedule is the `feeds` table; work is claimed with a conditional
  `UPDATE` (ADR-0007).
- **Outbound traffic** goes only through `Fetching::SafeHTTP` (ADR-0009): feed fetches, discovery,
  article pages (Stage 2), images for `/img/` (ADR-0011), AI providers (Stage 4, ADR-0022).

## Request flow: opening an article

1. The user clicks a card in `/unread`. The link points to `/unread/entries/812` with
   `data-turbo-frame="article_reader"` and `data-turbo-action="advance"`.
2. `Reader::EntryHandler` loads the `user_entries` row for `request.user` and entry 812 (404 if there
   is none), marks it read unless the request is a prefetch or precache, and renders the **full page**:
   sidebar, the `/unread` list with card 812 `aria-current="true"`, the reader with the entry.
3. Turbo swaps only `article_reader` and pushes the URL. The `list-state` controller moves
   `aria-current`, dims the card as read, sets `data-mobile-view="reader"` and reloads the
   `sidebar` frame for new counts.
4. Reload, a shared link or the phone's back button work the same way, because step 2 renders
   everything on the server (ADR-0003).

## Request flow: a feed fetch

1. The worker selects due feeds and claims each with
   `UPDATE feeds SET locked_until = now+5min WHERE id = ? AND locked_until <= now`.
2. `SafeHTTP` fetches with `If-None-Match` / `If-Modified-Since`, checking every resolved address
   and every redirect.
3. 304: schedule the next fetch. 200: `FeedParser` → for each item, `Sanitizer.clean` →
   `Feeds::Ingest` inserts or updates the entry and, for a new entry, one `user_entries` row per
   subscriber.
4. Failure: `failure_count + 1`, back-off per ADR-0008; 410 deactivates the feed.
5. `locked_until` back to 1970.

## Project layout

```
config/settings/{base,development,test,production}.cr   settings from ENV (ADR-0016)
config/routes.cr
src/project.cr, src/server.cr, manage.cr
src/apps/
  accounts/     users, invitations, sign-in/up/out, settings, admin pages, ClientIP, RequireSignIn
  feeds/        feeds, entries, subscriptions, folders, user_entries; Ingest; OPML; sidebar
  fetching/     SafeHTTP, FeedParser, Discovery, Sanitizer, Worker (loop, claim, back-off)
  reader/       list and entry handlers, reader partials, ImageProxyHandler
  extraction/   (Stage 2) Readability port, pipeline, robots.txt cache
  pwa/          (Stage 3) manifest, service worker route, offline page, position handler
  ai/           (Stage 4) providers, clients, results, filters
src/db/dialect.cr     the only backend-specific SQL (starts empty, ADR-0005)
src/assets/
  css/          tokens.css, layout.css, components.css, reader.css (cascade layers, ADR-0002)
  js/controllers/  theme, list_state, keyboard (Stage 1); offline, reading_position, swipe (Stage 3)
  js/vendor/    turbo, stimulus (pinned in the importmap)
  fonts/        Inter, Fraunces, Source Serif 4 (WOFF2 + OFL.txt)
  illustrations/  from docs/design-system/illustrations
src/locales/{en,de}.yml
src/templates/    layouts/app.html, layouts/auth.html, shared partials
spec/             crystal specs, spec/fixtures/ (feeds, pages, opml, xss corpus)
e2e/              Playwright (ADR-0020)
bin/              dev, setup, test-all, smoke-container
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
| `/sign-in`, `/sign-up` (`?invite=`) | GET, POST | 1.1 |
| `/sign-out` | POST | 1.1 |
| `/settings` | GET | 1.1 |
| `/settings/theme`, `/settings/locale`, `/settings/password` | POST | 1.1 |
| `/admin/users`, `/admin/invitations` | GET (invitations also POST) | 1.1 |
| `/admin/users/<id>/admin`, `/admin/users/<id>/delete`, `/admin/invitations/<id>/revoke` | POST | 1.1 |
| `/img/<sig>/<b64url>` | GET | 1.2 |
| `/feeds/new`, `/folders/new` | GET, POST | 1.3 |
| `/feeds/<id>/edit`, `/folders/<id>/edit` | GET, POST | 1.3 |
| `/feeds/<id>/refresh`, `/feeds/<id>/unsubscribe`, `/folders/<id>/delete` | POST | 1.3 |
| `/opml` (page), `/opml/export` | GET | 1.3 |
| `/opml/import` | POST | 1.3 |
| `/` | GET, redirects to `/unread` | 1.4 |
| `/unread`, `/starred`, `/today`, `/all`, `/feeds/<id>`, `/folders/<id>` | GET (`?before=`, `?show=all`) | 1.4 |
| `<scope>/entries/<entry_id>` | GET, marks read (ADR-0003) | 1.4 |
| `/sidebar` | GET (frame) | 1.4 |
| `/entries/<id>/star`, `/unstar`, `/read`, `/unread` | POST | 1.5 |
| `<scope>/mark-read` (`up_to=`) | POST | 1.5 |
| `/entries/<id>/full-text` | GET (frame), POST | 2.2 |
| `/manifest.webmanifest`, `/sw.js`, `/offline` | GET | 3.1 |
| `/entries/<id>/position` | POST | 3.3 |
| `/settings/ai`, `/settings/ai/test`, `/settings/ai/remove` | POST | 4.1 |
| `/entries/<id>/ai/summary`, `/entries/<id>/ai/translation` | POST | 4.2 |
| `/entries/<id>/ai/ask`, `/entries/<id>/ai/clear` | POST | 4.3 |
| `/settings/filters`, `/settings/filters/activity` | GET, POST | 4.4 |

## Data model

Integer primary keys everywhere (ADR-0018). Timestamps are UTC. Every foreign key to a user cascades
on delete. Columns marked **S2/S3/S4** are added by that stage's migrations, not before.

### `users` (marten-auth's `MartenAuth::User` plus)
| Column | Type | Notes |
| --- | --- | --- |
| `email`, `password` | from marten-auth | e-mail stored lower-cased, unique |
| `admin` | bool, default false | first user true (ADR-0004) |
| `theme` | string(8), default `system` | `system` / `light` / `dark` (ADR-0013) |
| `locale` | string(5), null | null = browser (ADR-0014) |
| `created_at`, `updated_at` | | |

### `invitations`
| Column | Type | Notes |
| --- | --- | --- |
| `token_digest` | string(64), unique | SHA-256 of the token |
| `created_by_id` | → users | |
| `used_by_id` | → users, null | |
| `expires_at`, `used_at` | time, `used_at` null | |
| `created_at` | | |

### `feeds` (shared)
| Column | Type | Notes |
| --- | --- | --- |
| `url` | string(2048), unique | updated on permanent redirects (ADR-0008) |
| `site_url` | string(2048), null | |
| `title` | string(255) | from the feed |
| `language` | string(16), null | from the feed, used as `lang` in the reader |
| `etag`, `last_modified` | string(255), null | conditional GET |
| `active` | bool, default true | false after 410 |
| `next_fetch_at` | time, indexed with `active` | |
| `locked_until` | time, default 1970-01-01 | claim (ADR-0007) |
| `failure_count` | int, default 0 | |
| `last_error` | string(32), null | `dns`, `timeout`, `gone`, `not-a-feed`, … |
| `last_fetched_at`, `last_success_at` | time, null | |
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
| `published_at` | time, indexed | |
| `extracted_html` | text, null | **S2**, sanitized |
| `extraction_status` | string(16), default `none` | **S2**: `none`, `pending`, `ok`, `failed`, `paywalled`, `blocked` |
| `extracted_at` | time, null | **S2** |
| `created_at`, `updated_at` | | |

### `folders`
`user_id` (→ users), `name` string(100) (unique with `user_id`), `position` int, timestamps. Flat,
one level (ADR-0018).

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
| `reading_progress` | int, default 0 | **S3**, 0–1000 |
| `position_updated_at` | time, null | **S3** |
| `created_at`, `updated_at` | | `updated_at` changes on every state change (ADR-0018) |

Indexes: (`user_id`, `read`, `published_at`), (`user_id`, `starred`, `published_at`),
(`user_id`, `feed_id`, `published_at`), (`user_id`, `updated_at`).

Typical queries, all on `user_entries` filtered by `user_id`:
- Unread list: `read = false ORDER BY published_at DESC, id DESC`, cursor `before=<published_at>,<id>`.
- Folder list: `feed_id IN (<feed_ids of the folder's subscriptions>)`.
- Sidebar counts: `SELECT feed_id, COUNT(*) … WHERE user_id = ? AND read = false GROUP BY feed_id`.
- Today: `published_at >= now - 24 hours` (no time zone is stored, so "today" means the last 24 hours).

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
- `SafeHTTP` options are passed per call, so Stage 4 can force HTTPS-only and public-only without
  changing feed fetching.

## Front end

- Shell markup follows `docs/design-system/demo.html` with the class prefix `app-` instead of
  `forage-`, three scroll columns at 1200 px and above, list plus reader from 768 px with the
  sidebar as a `popover` drawer, one view below 768 px with bottom navigation in lists only.
- Frames: `sidebar` (lazy reload after state changes), `article_list` (the list and its
  pagination frames), `article_reader`.
- Stimulus controllers, Stage 1: `theme` (mirrors the theme into `localStorage` for signed-out
  pages), `list-state` (selection, read styling, mobile view, sidebar reload, list scroll
  position after Turbo updates), `keyboard` (`j`/`k` next/previous, `s` star, `m` toggle read,
  `o` open original, `?` help dialog).
- No inline scripts, no inline styles, no inline event handlers (ADR-0017).
