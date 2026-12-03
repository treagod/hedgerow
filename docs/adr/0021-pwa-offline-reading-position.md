# ADR-0021: Installable PWA, offline reading, reading position (Stage 3)

Status: Accepted (2026-11-17)

Amended 2026-12-02 (Phase 3.1 review): until the account boundary below lands (Phase 3.2), the
service worker stores nothing private. It caches only fingerprinted assets, fonts and `/offline`;
page navigations and `/img/` go to the network and are never stored, so offline every page is
`/offline`. The 3.1 worker already deployed did store pages and images; activation of the new one
deletes those caches. `POST /sign-out` sends `Clear-Site-Data: "cache", "storage"` from now on, not
from 3.2. A navigation without an answer after 4 s gets `/offline` (no copy to wait for). The cache
version is the build stamp of the server plus the asset hash (a template-only deploy changes
`/offline`). The worker keeps `skipWaiting()` so the private-cache cleanup reaches open tabs at
once, and keeps the previous deploy's static cache (served only when the network no longer has a
file), so a tab opened before the deploy still loads its old asset URLs. Cleanup deletes only
`hedgerow-<16 hex>-static|images|pages` caches. The manifest is `Cache-Control: private, no-store`.
Phase 3.2 brings page and image caching back under the rules below.

## Decision
**Install**
- `/manifest.webmanifest`: name "Hedgerow", `start_url` `/unread`, `scope` `/`, `display`
  `standalone`, `theme_color` and `background_color` from the canvas token of each theme, icons
  192 and 512 px (plus maskable variants) rendered once from `brand-leaf.svg` and committed as PNG.
  `apple-touch-icon` 180 px. `<meta name="apple-mobile-web-app-capable">` is not used (deprecated);
  the manifest is enough.
- `/sw.js` is served from the root with `Cache-Control: no-cache`. Plain JavaScript, no Workbox,
  no build step. Cache names carry the build stamp and the asset manifest's hash, so a deploy
  replaces them.

**Caching rules in the service worker**
- Fingerprinted assets and fonts: cache first.
- `/img/…` (ADR-0011): cache first, at most 400 entries, oldest evicted.
- Page navigations: network first with a 4 s timeout, then the cached copy, then `/offline`.
- Nothing else is cached. POST requests are never cached.

**Offline reading**
- After a list page loads online, the `offline` controller sends the service worker the URLs of the
  first 20 unread entries of that list. The worker fetches each with `X-Hedgerow-Precache: 1`
  (does not mark read, ADR-0003) and the images in it, and keeps at most 200 entry pages.
- Offline, cached entries open normally; a banner says "Offline: showing saved articles". The
  list is the cached copy of the last list page.
- State changes made offline (opening an entry marks it read; star, unstar, mark unread; reading
  position) are written to an IndexedDB queue by the service worker and replayed in order when a
  request succeeds again, on the `online` event, and on every page load. Where Background Sync
  exists it triggers the replay too.
- **CSRF on replay**: queued requests store no token, because it may be stale by the time they
  are sent. A replay is started by a page: the `offline` controller posts the page's current
  `<meta name="csrf-token">` to the service worker with the "replay" message, and the worker sends
  it as `X-CSRF-Token` (ADR-0017, corrected 2026-11-20) on every request of that run; cookies go along as for any
  same-origin fetch. A Background Sync event without an open page asks an open window for the
  token (`clients.matchAll`) and, when there is none, waits for the next page load. A 403 stops the
  run and keeps the queue for the next page load; a 404 drops that one item.

**Accounts on one device**
- Entry URLs are the same for every user (feeds are shared, ADR-0006), so cached pages and queued
  changes must never cross accounts. The service worker stores the user id they belong to.
- On every page load the `offline` controller sends the worker the signed-in user's id (rendered
  as `data-user-id` on `<body>`). If it differs from the stored id, the worker deletes the entry
  cache, the cached list pages and the queue, then stores the new id. Replay runs only after this
  check, and never without a known user. This covers sign-out, session expiry and a password
  change that ends the session (ADR-0017).
- The `POST /sign-out` response sends `Clear-Site-Data: "cache", "storage"`, which also works
  without JavaScript. The check above stays, because a session can end without signing out.

**Reading position**
- Stored per user and entry: `user_entries.reading_anchor` (index of the content block at the top
  of the viewport, counted over the reader's direct children), `reading_source` (`feed` or `full`:
  whether the index counts the feed content or the extracted full text, ADR-0012),
  `reading_progress` (0–1000, for display) and `position_updated_at`.
- The `reading-position` controller sends all three plus `at`, the client's time of the reading,
  at most every 5 s while the reader scrolls and on `visibilitychange` to hidden, via
  `POST /entries/<id>/position` with `keepalive`. The server stores the write only when `at` is
  newer than `position_updated_at` and then sets `position_updated_at = at`; an `at` more than
  5 minutes ahead of the server clock is taken as the server's time. So a position replayed late
  from an offline phone never overwrites a newer one from the desktop.
- On open the server renders `data-reading-anchor` and `data-reading-source`; the controller scrolls
  that block into view and announces "Continued at 40 %" in a polite live region. When the reader
  shows the other source than the one stored (full text arrived since), it scrolls to the same
  progress fraction instead. Anchoring to a block, not to a pixel offset, gives the same place on a
  phone and a desktop.
- Progress is shown with a `<progress>` element (no style attribute, ADR-0017).

**Touch and mobile reading**
- `swipe` controller in the reader: a horizontal swipe of at least 80 px, at most 30° off the
  horizontal, not starting within 24 px of a screen edge (the system back gesture), follows the
  reader's next/previous link (ADR-0003, built in Phase 1.4). The links are visible buttons too;
  `j`/`k` do the same. Without a link in that direction the swipe does nothing.
- The reader toolbar hides while scrolling down and returns on scrolling up (design system rule),
  in the `reading-position` controller, which already listens to scroll.

**What is documented as iOS and iPadOS limits** (README section "Installing on iPhone and iPad";
every statement is checked on a current device in Phase 3.4 and dated):
- Installing is manual (Share, then "Add to Home Screen"); there is no install prompt.
- The installed app has its own storage and cookies, separate from Safari: the user signs in again
  inside it.
- No Background Sync and no periodic background fetch: saved articles refresh only while the app
  is open and online, and offline changes are sent the next time it is opened online.
- Storage may be evicted under storage pressure or after a period without use, so offline articles
  can disappear; the app shows how many are saved.
- Behaviour in the EU changed during 2024 under the Digital Markets Act; the README states what was
  verified, with the iOS version.

## Consequences
- Offline is "the last lists you opened, and their newest unread articles", not a full mirror.
- When a session expires without sign-out, its saved articles stay readable offline on that device
  until someone signs in online. Offline reading needs data on the device; that is the trade.
- The `GET` that marks an entry read must keep honouring the precache header, or prefetching would
  mark everything read. A spec guards it.
