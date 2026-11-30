# ADR-0012: Full-text extraction with our own Readability port (Stage 2)

Status: Accepted (2026-11-13). Based on the spike in `docs/spike-readability.md`: GO.

Corrected 2026-11-29 (Phase 2.2 review, owner's decision): a page declares `isAccessibleForFree`
false in any of three formats, and each one counts: JSON-LD, Microdata
(`itemprop="isAccessibleForFree"`) and RDFa (`property="isAccessibleForFree"`).

## Context
Many feeds carry only a summary. The spike ran three extractors over 29 real articles. Our lexbor
port of Mozilla Readability's algorithm returned the full text for all 25 fetched, non-paywalled
articles, in a median of 18 ms. `dsisnero/readability.cr` failed or was partial on 4 and lost images
on 3. Mozilla's own implementation lost every code block on two articles.

## Decision
- **Extractor**: `Extraction::Readability`, a port of Readability.js's `_grabArticle` and
  `_prepArticle` on `kostya/lexbor`, starting from `docs/spike/own_extractor.cr`. It keeps the two
  deviations the spike found necessary:
  1. class and id matching ignores utility-CSS tokens (any token containing `:`, `[` or `/`, and
     `overflow-*`);
  2. conditional cleaning never removes a block that contains a `<pre>` or a data table.
  Unlike the spike, it also turns `<br><br>` chains into `<p>` (Readability.js's `_replaceBrs`)
  and resolves relative URLs against `<base href>` when the page has one.
  The file carries Mozilla's Apache-2.0 notice (ADR-0019).
- **Feed first.** The reader shows the feed's content. Extraction runs only when
  - the subscription's `full_text` setting is `always`, or
  - it is `auto` (default) and the feed's content has under 1000 characters of text, or
  - the user presses "Load full text" on an entry.
  `never` switches the first two off.
- **Where it runs**: the worker extracts entries with `extraction_status = "pending"` after
  ingest, at most one request per host at a time. If a user opens an entry that is still pending,
  a lazy `<turbo-frame src="/entries/<id>/full-text">` does it inside that request (10 s limit).
  The result is stored on the shared entry, so it is fetched once for all users. (Claim, retries
  and re-extraction: ADR-0007; the deadline: ADR-0009.)
- **Pipeline** for one entry: check robots.txt for the page (cached per host for 24 h; disallowed
  means `extraction_status = "blocked"`); fetch through `SafeHTTP`; look for paywall signals;
  extract; sanitize (ADR-0010); store `extracted_html` and `extraction_status = "ok"`. Under 200
  characters of text counts as `failed`.
- **Paywalls are never bypassed.** If the page declares schema.org `isAccessibleForFree: false`, or
  answers 401, 402 or 403, the status is `paywalled` and no extracted text is stored or shown, even
  when the HTML happens to contain the article (the spike saw exactly that). Hedgerow sends no
  cookies, no referrer tricks, no crawler User-Agent, and uses no archive or cache services.
- **Reader states**: "Feed content", "Full text", "Preview only: this article is behind a
  paywall", "Full text could not be loaded". Every state shows the link to the original.

## Consequences
- Paywall detection cannot be complete: the spike found a subscriber-only page with no signal at
  all, where every extractor returned the teaser. The always-visible link to the original is the
  answer to that, not more heuristics.
- Known gaps of the port, none of which showed in the spike: no byline or date extraction (the
  feed has both), no multi-page articles, no pages that render their text with
  JavaScript.
- Extraction quality is guarded by fixtures in `spec/fixtures/extraction/`. They must be synthetic
  or freely licensed; the spike's pages are private and stay out of the repository.
