# ADR-0021: Installable PWA, offline reading, reading position (Stage 3)

Status: Proposed (2026-11-12)

## Decision
**Install**
- `/manifest.webmanifest`: name "Hedgerow", `start_url` `/unread`, `scope` `/`, `display`
  `standalone`, `theme_color` and `background_color` from the canvas token of each theme, icons
  192 and 512 px (plus maskable variants) rendered once from `brand-leaf.svg` and committed as PNG.
  `apple-touch-icon` 180 px. `<meta name="apple-mobile-web-app-capable">` is not used (deprecated);
  the manifest is enough.
- `/sw.js` is served from the root with `Cache-Control: no-cache`. Plain JavaScript, no Workbox,
  no build step. Cache names carry the asset manifest's hash, so a deploy replaces them.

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
  exists it triggers the replay too. Replays use the same CSRF header as other fetches.

**Reading position**
- Stored per user and entry: `user_entries.reading_anchor` (index of the content block at the top
  of the viewport, counted over the reader's direct children) and `reading_progress` (0–1000,
  for display), plus `position_updated_at`.
- The `reading-position` controller sends both at most every 5 s while the reader scrolls and on
  `visibilitychange` to hidden, via `POST /entries/<id>/position` with `keepalive`. Last write wins
  by server time.
- On open the server renders `data-reading-anchor`; the controller scrolls that block into view and
  announces "Continued at 40 %" in a polite live region. Anchoring to a block, not to a pixel
  offset, gives the same place on a phone and a desktop.
- Progress is shown with a `<progress>` element (no style attribute, ADR-0017).

**Touch and mobile reading**
- `swipe` controller in the reader: a horizontal swipe of at least 80 px, at most 30° off the
  horizontal, not starting within 24 px of a screen edge (the system back gesture), follows the
  reader's next/previous link. The links are visible buttons too; `j`/`k` do the same.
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
- The `GET` that marks an entry read must keep honouring the precache header, or prefetching would
  mark everything read. A spec guards it.
