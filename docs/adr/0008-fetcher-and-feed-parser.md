# ADR-0008: Our own fetcher and feed parser

Status: Accepted (2026-11-17)

Corrected 2026-11-30 (owner's decision): the entry image no longer falls back to the first `<img>`
in the content. That image is the full article image (one measured feed: a 3000×2400 PNG of
5.5 MB), fetched through the buffering image proxy for a 106 px list thumbnail on every first view
of the list. Only what the feed offers as an image counts; an entry without one has no thumbnail.

Corrected 2026-11-24 (Phase 1.3): the back-off formula counts the failure just recorded, and
the jitter is added after the 24 h cap.

Corrected 2026-11-23 (Phase 1.2 review): the 5-candidate cap applies only to the steps that read
the page; all seven well-known paths are tried (owner's decision).

## Context
The spike (`docs/spike-readability.md`) tried `kritoke/fetcher.cr`. It builds and is maintained, but
it refuses cross-host redirects (both FeedBurner feeds in the test failed), reports neither the
final URL nor a 304, sends a Chrome User-Agent by default, and brings Reddit, YouTube and release
drivers, caches and singletons Hedgerow does not need. No maintained standalone feed parser or OPML
shard exists for Crystal. The spike's own fetcher and parser were 330 lines.

## Decision
Write both, on the standard library.

**Fetcher** (`Fetching::SafeHTTP`, used for feeds, pages and images; SSRF rules in ADR-0009)
- User-Agent: `Hedgerow/<version> (feed reader; +<HEDGEROW_CONTACT_URL>)`; the part after the
  semicolon is omitted when the variable is unset. Never a browser string.
- Limits: connect 10 s, read 20 s, and a whole-request deadline including redirects that each
  caller sets (ADR-0009: 30 s in the worker, 10 s inside a web request); at most 5 redirects; body
  at most 5 MB for feeds and pages, 10 MB for images. Exceeding one is an error.
- Returns status, headers, body, the final URL and the redirect chain.
- UTF-8 bodies are never transcoded (the spike lost characters doing that); other charsets are
  converted, falling back to UTF-8 with invalid bytes replaced.

**Conditional GET**: store `ETag` and `Last-Modified` per feed, send `If-None-Match` and
`If-Modified-Since`. A 304 counts as success with no new entries.

**Parser** (`Fetching::FeedParser`): RSS 2.0, RSS 1.0 (RDF), Atom 1.0 with `XML` (options `NONET`,
no entity substitution, no recover mode), JSON Feed 1.0/1.1 with `JSON`. Output is one struct for
all formats: feed title, site URL, language (RSS `<language>`, Atom `xml:lang` on the root, JSON
Feed `language`), entries (guid, URL, title, author, content HTML, summary, published time, image
URL from `media:thumbnail`, `media:content` that is an image, or an image enclosure (JSON Feed `image`); never from
the content). Relative URLs in an entry are resolved against the entry URL; when that is missing or
itself relative, against the feed's site URL; when that is missing too, against the feed URL
(after redirects). A relative site URL is resolved against the feed URL. Only the 200 newest items
are passed on (ADR-0025).

**Discovery** (`Fetching::Discovery`), in this order, each candidate confirmed by parsing it:
the URL itself; `<link rel="alternate">` with a feed type; `<a href>` that looks like a feed
(`/feed`, `/rss`, `/atom`, `.xml`, `.rss`, `.atom`); the paths `/feed`, `/feed.xml`, `/rss`,
`/rss.xml`, `/atom.xml`, `/index.xml`, `/feed.json`. A bare host without a DNS record is retried
with `www.`. Discovery stops at the first step that confirms at least one feed; in the two steps that read
the page (`<link>` and `<a href>`) at most 5 candidates are tried, the well-known paths are all
tried in order, and when several are confirmed the user chooses. The whole discovery,
every request included, shares one 10 s deadline (ADR-0009); when it runs out the user gets
"No feed found in time".

**After each fetch** (`base` = `HEDGEROW_FETCH_INTERVAL_MINUTES`, default 30)

| Outcome | `failure_count` | Next fetch |
| --- | --- | --- |
| 200 with a parsable feed, or 304 | 0 | `base` |
| DNS, connect, TLS, timeout, 5xx, 403, 404, 200 that is not a feed, too large | +1 | `min(base × 2^failure_count, 24 h)` plus 0–10 % jitter, with `failure_count` after this failure (the first failure waits 2 × base) and the jitter added after the cap (24–26.4 h at most) |
| 429 or 503 with `Retry-After` | +1 | the later of `Retry-After` and the row above, at most 24 h |
| 410 | +1 | never: `active = false` |

- A chain that starts with 301 or 308 and ends in a parsable feed replaces `feeds.url` with the
  final URL (normalized, ADR-0027), unless another feed already has its `url_key`. 302 and 307
  never change it.
- `last_error` keeps a short class name (`dns`, `timeout`, `gone`, `not-a-feed`, …) and
  `last_success_at` the last good fetch. From 10 consecutive failures on, the UI flags the feed.
- **410 is not final.** The feed edit page of a deactivated feed says "This feed is gone (since
  <date>)" with a "Try again" button; it posts to `/feeds/<id>/refresh`, which sets `active =
  true`, `failure_count = 0` and `next_fetch_at = now`. Any subscriber can press it.
  Subscribing to a deactivated feed fetches it inline and tells the user the result (ADR-0027).

**robots.txt**: feeds a user subscribed to are fetched regardless of robots.txt, as every feed
reader does: the user asked for that URL, and GitHub, for one, disallows `/*.atom` for all agents
while advertising those feeds. Article pages fetched for extraction do honour robots.txt (ADR-0012).

## Consequences
- We own about 400 lines of fetch and parse code and its tests. Fixtures cover every row of the
  table above and all four formats; the spike saw no JSON Feed and no RSS 1.0 in the wild.
- Feed quirks will keep turning up. Each one becomes a fixture.
