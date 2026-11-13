# Spike: full-text extraction and feed fetching

Run on 2026-11-12 with Crystal 1.21.0. This is the public summary. The raw pages, the per-article
output and the list of personal feeds are private and not in this repository; personal feeds
appear here only as "personal feed pNN".

## Verdict

**GO** for full-text extraction with our own port of Mozilla Readability's algorithm on
`kostya/lexbor` ("own" below; the code is in [`spike/own_extractor.cr`](spike/own_extractor.cr)).
On 29 fetched articles it returned the full text of every article that was not paywalled, kept
every image and code block the reference kept, and did better than Mozilla's own implementation
on two articles. Median 18 ms per article.

**NO-GO** for `dsisnero/readability.cr` and `kritoke/fetcher.cr` as dependencies (reasons below).
The decisions that follow from this are ADR-0008 (fetcher and parser) and ADR-0012 (extraction).

## Method

- **Sample**: 31 articles from 22 feeds, the newest one or two entries of each: 16 articles from
  10 personal feeds (mostly developer blogs) and 15 from 12 public sources (tagesschau, Spiegel,
  Stratechery, Construction Physics, the Netflix tech blog, Coding Horror, 404 Media, CSS-Tricks,
  Quanta, The Verge, Colossal, Simon Willison). 29 pages were fetched, two answered 403.
- **Fetching**: an honest User-Agent naming the spike, robots.txt honoured for feeds and pages,
  2 s between requests to one host, 5 MB body limit, 10 s connect and 20 s read timeouts.
- **Candidates**: own (about 430 lines, Readability.js's `_grabArticle` and `_prepArticle` on
  lexbor); `dsisnero/readability.cr` at `37bf538`; Mozilla `@mozilla/readability` 0.5.0 on jsdom
  22 under Node as a reference only (it cannot ship in a Crystal binary).
- **Scoring**: the reference is the feed's own content when the feed carries the full text (the
  author's version, independent of every extractor), otherwise Mozilla's output. Recall is the
  share of the reference's text blocks (40 or more characters, weighted by length) found in the
  candidate: `full` from 0.90, `partial` 0.30 to 0.89, `failed` below. Where Mozilla was the
  reference, the start and end of nine outputs were read by hand. Two verdicts were set by hand:
  Stratechery's two posts are subscriber-only with no machine-readable signal (`paywalled*`), and
  Colossal's 29 % "missing" is a membership appeal that exists only in the feed (`full`).

## Does the feed already carry the full text?

| Feed carries | Personal feeds (16 articles) | Public sources (15 articles) |
| --- | --- | --- |
| full | 15 | 5 |
| partial | 1 | 2 |
| summary | 0 | 6 |
| teaser only | 0 | 2 |

Every summary or teaser was under 700 characters of text; every full entry was over 1,000 except
one short announcement (791). That is where ADR-0012's 1,000-character threshold comes from.

## Extraction results

| Article | Feed carries | Feed chars | Reference | Mozilla (ref. only) | own / lexbor | readability.cr | Images own/moz/rcr | `<pre>` own/moz/rcr |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| p01-1 | full | 7677 | feed | full (1.00) | full (1.00) | full (1.00) | 0/0/0 | 5/5/5 |
| p01-2 | full | 21491 | feed | full (1.00) | full (1.00) | full (1.00) | 0/0/0 | 11/11/11 |
| p02-1 | full | 6347 | feed | full (0.98) | full (0.98) | full (0.98) | 0/0/0 | 0/0/0 |
| p02-2 | partial | 791 | moz | full (1.00) | full (1.00) | full (1.00) | 0/0/0 | 0/0/0 |
| p03-1 | full | 8719 | feed | full (1.00) | full (1.00) | full (1.00) | 3/3/0 | 0/0/0 |
| p04-1 | full | 9374 | feed | full (1.00) | full (1.00) | full (1.00) | 0/0/0 | 6/6/6 |
| p04-2 | full | 9003 | feed | full (1.00) | full (1.00) | full (1.00) | 0/0/0 | 10/10/10 |
| p06-1 | full | 8461 | feed | full (1.00) | full (1.00) | full (1.00) | 1/1/1 | 0/0/0 |
| p07-1 | full | 3644 | feed | full (1.00) | full (1.00) | full (1.00) | 1/1/1 | 0/0/0 |
| p07-2 | full | 5811 | feed | full (1.00) | full (1.00) | full (1.00) | 2/2/2 | 0/0/0 |
| p08-1 | full | 1042 | feed | full (1.00) | full (1.00) | full (1.00) | 1/1/0 | 0/0/0 |
| p09-1 | full | 6393 | feed | full (0.97) | full (0.97) | full (0.97) | 2/2/2 | 0/0/0 |
| p09-2 | full | 3395 | HTTP 403 | not fetched | not fetched | not fetched | – | – |
| p10-1 | full | 24231 | feed | partial (0.70) | full (0.93) | full (0.93) | 0/0/0 | 34/0/34 |
| p10-2 | full | 28013 | feed | partial (0.62) | full (0.98) | partial (0.89) | 0/0/0 | 52/0/49 |
| p11-1 | full | 6678 | feed | full (1.00) | full (1.00) | full (1.00) | 8/8/0 | 0/0/0 |
| tagesschau | summary | 230 | moz | full (1.00) | full (1.00) | full (1.00) | 1/1/12 | 0/0/0 |
| Spiegel 1 | summary | 206 | moz | full (1.00) | full (1.00) | partial (0.30) | 2/0/0 | 0/0/0 |
| Spiegel 2 | summary | 219 | moz | full (1.00) | full (1.00) | failed (0.28) | 6/0/0 | 0/0/0 |
| Stratechery 1 | teaser | 139 | moz | paywalled* | paywalled* | paywalled* | 9/8/9 | 0/0/0 |
| Stratechery 2 | teaser | 138 | moz | paywalled* | paywalled* | paywalled* | 9/8/9 | 0/0/0 |
| Construction Physics | full | 4179 | feed | paywalled | paywalled | paywalled | 2/2/2 | 0/0/0 |
| Netflix tech blog | full | 15545 | HTTP 403 | not fetched | not fetched | not fetched | – | – |
| Coding Horror | full | 4029 | feed | full (1.00) | full (1.00) | full (1.00) | 10/10/9 | 0/0/0 |
| 404 Media | full | 5794 | feed | full (1.00) | full (0.98) | full (1.00) | 0/0/0 | 0/0/0 |
| CSS-Tricks 1 | summary | 350 | moz | full (1.00) | full (1.00) | full (1.00) | 0/0/0 | 2/2/2 |
| CSS-Tricks 2 | summary | 287 | moz | full (1.00) | full (1.00) | full (1.00) | 12/12/12 | 9/9/9 |
| Quanta | summary | 404 | moz | full (1.00) | full (0.97) | full (0.94) | 1/1/1 | 0/0/0 |
| The Verge | partial | 678 | moz | paywalled | paywalled | paywalled | 3/3/0 | 0/0/0 |
| Colossal | full | 1032 | feed | full (0.71) | full (0.71) | full (0.71) | 7/7/8 | 0/0/0 |
| Simon Willison | partial | 1361 | moz | full (1.00) | full (1.00) | full (1.00) | 0/0/0 | 2/2/2 |

| Verdict | Mozilla (ref. only) | own / lexbor | readability.cr |
| --- | --- | --- | --- |
| full | 23 | 25 | 22 |
| partial | 2 | 0 | 2 |
| failed | 0 | 0 | 1 |
| paywalled (signal in the page) | 2 | 2 | 2 |
| paywalled* (no signal, found by reading) | 2 | 2 | 2 |
| not fetched (403) | 2 | 2 | 2 |

### own (lexbor)
- Full text on all 25 fetched, non-paywalled articles.
- Images: the same count as Mozilla everywhere, except the two Spiegel articles, where it keeps 2
  and 6 images Mozilla drops.
- Code blocks: the same `<pre>` count and line breaks as the feed or Mozilla; `language-*` classes
  survive.
- Two deliberate deviations from Readability.js, both found on p10, a site styled with utility
  CSS classes:
  1. class and id matching ignores utility-CSS tokens (anything containing `:`, `[` or `/`, and
     `overflow-*`). Readability matches substrings, so `overflow-hidden` and
     `group-[.is-code-tabs]:hidden` hit its negative pattern `hidden`;
  2. conditional cleaning never removes a block that holds a `<pre>` or a data table.
  Without them the port behaved exactly like Mozilla there: all 34 and 52 code blocks and one
  table gone.
- Known gaps, none of which showed here: no `<br><br>` to `<p>` conversion, no byline or date
  extraction, no multi-page articles.

### dsisnero/readability.cr
- Builds on Crystal 1.21 and passes its 169 specs, but only with `shards install --production`:
  its pinned ameba (a development dependency) does not compile on 1.21.
- Failed or partial on both Spiegel articles, The Verge and p10-2; lost every image on three
  feeds and added 11 unrelated images on tagesschau.
- One day of commits (May 2026), no tags, built on `kostya/myhtml`, last pushed April 2025.

### Mozilla Readability.js (reference)
- Partial on both p10 articles for the reason above: Firefox's Reader View shows those posts
  without any code.
- Needs Node and jsdom.

### Speed
Median and maximum per article, including process start: own 18 / 113 ms, readability.cr
35 / 264 ms, Mozilla on jsdom 125 / 358 ms. The largest page was 1.1 MB.

## Paywalls

| Article | Signal in the page | What an anonymous fetch returns |
| --- | --- | --- |
| Construction Physics (Substack) | schema.org `isAccessibleForFree: false` | The free preview; the feed has the same preview |
| The Verge | schema.org `isAccessibleForFree: false` | The complete text of a short article; the metered paywall is enforced by script |
| Stratechery (2) | none | A teaser and a subscription FAQ |
| Spiegel (2) | `isAccessibleForFree: true` | Free articles |

No extractor tried to get around anything; each returned what the server sent. The Verge is the
case that matters: the full text is in the HTML although the publisher marks the article as not
free, so showing it would bypass a metered paywall. ADR-0012 therefore treats the signal (and 401,
402, 403) as "store and show no extracted text". Stratechery shows that detection cannot be
complete; the always-visible link to the original is the answer.

## Feeds, redirects, errors

An old feed-reader export of 9 feeds, fetched again:

| Result | Feeds | Redirect chain |
| --- | --- | --- |
| ok | 2 | 301 → 301 → 200 (http to https, then a new host); 301 → 200 |
| ok | 2 | 200 |
| ok, two FeedBurner feeds | 2 | 302 → 200 and 302 → 301 → 200, ending on another host |
| not a feed | 2 | 200 with an HTML page (one after 301 → 301) |
| gone | 1 | 301 → 404 |

- Error classes seen: DNS failure, 403, 404, 410, 200 with HTML. Not seen: timeouts, TLS errors,
  5xx, redirect loops; the test suite needs fixtures for those.
- Feeds that start with a 301 and end in a working feed should have their stored URL moved; the
  FeedBurner feeds start with a 302 and must keep theirs (ADR-0008).
- Conditional GET: 19 of 22 live feeds send `ETag` or `Last-Modified`, and all 19 answered 304 to
  a conditional request.
- **GitHub's robots.txt disallows `/*.atom$` for every agent**, while GitHub advertises those
  feeds. A reader that applies robots.txt to feeds cannot subscribe to any GitHub release feed, so
  ADR-0008 fetches subscribed feeds regardless of robots.txt and applies it to article pages only.
- One personal newsletter's site URL in the export was dead (no DNS record; `www.` answered 410).
  Started from its current page, discovery found the feed only through an `<a href>` link; the
  page had no `<link rel="alternate">`. ADR-0008's discovery order includes that step.
- **A bug worth remembering:** `String.new(bytes, "utf-8", invalid: :skip)` silently dropped single
  characters from valid UTF-8 bodies. Article URLs lost a letter (three 404s) and libxml's recover
  mode hid the damage in a feed (9 entries parsed instead of 25). The production fetcher never
  transcodes UTF-8 and never parses in recover mode (ADR-0008).

### kritoke/fetcher.cr
- Builds, 425 specs pass, actively maintained.
- Refused both FeedBurner feeds ("External redirect blocked"); a moved feed is normal for a reader.
- Reports no final URL, no redirect chain and no "not modified" state.
- Sends a Chrome User-Agent by default and bundles Reddit, YouTube and release-page drivers, a
  cache, a rate limiter and a circuit breaker with process-wide singletons. Hedgerow needs none of
  that and must do its SSRF checks at the socket anyway (ADR-0009).

## Limits of this spike
- 29 articles, weighted towards developer blogs with clean markup.
- For 13 public articles the only reference is Mozilla, checked by reading start and end.
- No paywalled news article with a hard paywall, no JSON Feed, no RSS 1.0, no page that renders
  its text with JavaScript.
- The spike fetcher had no SSRF protection; that is Phase 1.2.
