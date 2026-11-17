# ADR-0027: Adding feeds: URL normalization, OPML names, per-user limits

Status: Accepted (2026-11-17)

## Context
Feeds are shared (ADR-0006), so two spellings of one feed URL must not become two feeds. OPML
import creates feeds without fetching them, and a signed-in user can cause outbound requests and
rows; both need limits.

## Decision
**URL normalization** (`Feeds::FeedURL.normalize`, applied to every URL before it is looked up or
stored: user input, discovery results, OPML, permanent redirects)
- Scheme and host lower-cased; IDN host in punycode; default port (`:80` for `http`, `:443` for
  `https`) removed; fragment removed; empty path becomes `/`. Path and query keep their case and
  order.
- `feeds.url` stores the normalized URL. `feeds.url_key` (unique) is the normalized URL without
  scheme and without one trailing `/` (`example.com/feed`). Lookups use `url_key`, so `http://` and
  `https://`, and `/feed` and `/feed/`, find the same feed. The URL stored is the first one seen,
  replaced by a permanent redirect (ADR-0008) unless another feed has that `url_key`.

**Subscribing**
- A feed found by `url_key` is not fetched again; the user gets the existing entries (ADR-0006,
  ADR-0025). Only a new feed is fetched inside the request (ADR-0007).
- An existing **inactive** feed (410, ADR-0008) is fetched inside the request like a new one. On
  success it is active again for everyone; on failure the user sees "This feed is gone (since
  <date>)" and no subscription is created.

**OPML import** (limits from ADR-0017)
- A new feed gets `feeds.title` from the outline's `title`, else `text`, else the `xmlUrl`'s host;
  the first successful fetch replaces it with the feed's own title.
- The outline's name becomes `subscriptions.title` when it differs from the feed's current title.
  On a feed's first successful fetch, `Feeds::Ingest` clears every `subscriptions.title` that
  equals the fetched title, so names copied from another reader do not freeze.
- Export writes `title` and `text` as the subscription's title, else the feed's, and `xmlUrl` /
  `htmlUrl` from the feed.

**Per-user limits**
- At most `HEDGEROW_MAX_SUBSCRIPTIONS` (default 1,000) subscriptions and 200 folders per user. An
  OPML import adds subscriptions up to the limit and reports the rest as skipped. Folders beyond
  the folder limit are not created; their feeds are imported without a folder, and the import
  report lists the skipped folders.
- Signed-in routes that cause outbound requests are throttled per user as well as per client
  address (ADR-0017).

## Consequences
- Two genuinely different feeds at `http://x/feed` and `https://x/feed/` cannot both exist. Not
  seen in practice; accepted.
- Specs: `HTTP://Example.COM:80/feed/#x` and `https://example.com/feed` give one feed; the limit
  holds for the form and for OPML; an OPML name survives export and import into a new user.
