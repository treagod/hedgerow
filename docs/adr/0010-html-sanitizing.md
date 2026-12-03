# ADR-0010: Strict HTML sanitizing of all feed and extracted content

Status: Accepted (2026-11-17)

## Context
Feed content and extracted pages are attacker-controlled HTML that Hedgerow shows inside its own
origin, next to the user's session.

## Decision
- **One function**, `Fetching::Sanitizer.clean(html, base_url) : String`, is the only way content
  HTML enters the database. Templates output stored content with `|safe` in exactly one place, the
  reader partial. The raw input is never stored.
- **Three passes, one authoritative tree.** Browsers parse with HTML5 rules; libxml2 (used by
  `straight-shoota/sanitize`) does not, and markup that one parser reads as text the other can read
  as a tag (mutation XSS). So:
  1. `sanitize` (pinned by commit, as in the owner's other projects) applies the allowlist below.
  2. lexbor, an HTML5 parser, parses that output, does the rewrites below, **applies the same
     allowlist again on its own tree**, and serializes that tree. Only this serialization is ever
     stored.
  3. The result is parsed by lexbor once more; if it does not serialize to the identical string,
     the content is not stored and the reader shows the plain-text summary with the link to the
     original.
- **Allowed elements**: `p br hr h2 h3 h4 h5 h6 blockquote pre code em strong b i u s del ins sub sup
  mark small abbr cite q kbd samp var time ul ol li dl dt dd figure figcaption img a table thead
  tbody tfoot tr th td caption details summary span div`. `h1` is turned into `h2`.
  Everything else is removed; for `script`, `style`, `iframe`, `object`, `embed`, `form`, `svg`,
  `math`, `template`, `noscript` and `base` the content goes too.
- **Allowed attributes**: `href` on `a`; `src`, `alt`, `width`, `height` on `img`; `title` on
  `abbr`; `datetime` on `time`; `start` on `ol`; `colspan`, `rowspan` on `th` and `td`; `class` on
  `code` and `pre` only when it matches `language-[a-z0-9+#-]+`. No `style`, `id`, `on*`, `data-*`,
  `srcset` or other `class`.
- **URLs**: resolved against `base_url` first. `href` may be `http`, `https` or `mailto`; `img src`
  only `http` or `https`. Anything else drops the attribute (the link text stays, the image goes).
- **Rewrites**: every `a` gets `rel="noopener noreferrer nofollow"` and `target="_blank"`. Every
  `img` gets `loading="lazy"` and `decoding="async"` and keeps its **original absolute URL** in
  `src`. Images with a width or height of 1 or 0 are removed (tracking pixels). A video or frame
  embed from a known host is replaced by a plain link to it.
  Added 2026-12-03 (owner-reported after Phase 3.1): only that embed link gets its URL as its
  text. A link left with nothing to show (a heading's permalink whose icon was an `svg`, a blank
  one) is removed, a link marked `aria-hidden="true"` goes with its content, and so does a link
  inside a heading whose text is its own URL with a fragment (what such a permalink got before, so
  `resanitize` repairs stored text).
- **Image URLs are signed at render time**, not at sanitize time: the reader partial passes stored
  HTML through `Reader::ImageURL.rewrite`, which replaces each `img src` with a signed `/img/` URL
  (ADR-0011) on a lexbor tree. Rotating the secret key therefore never breaks stored images, and
  `resanitize` never sees proxy URLs, so nothing is proxied twice. If a render forgot the rewrite,
  the CSP (`img-src 'self' data:`) blocks the original URL; it fails closed.
- The summary shown in list cards is plain text: tags stripped, entities decoded, 300 characters,
  escaped by the template like any other string.
- **Second line of defence**: the Content-Security-Policy in ADR-0017 forbids inline scripts, remote
  scripts, frames and remote images, so a sanitizer miss cannot run script or call home.

## Consequences
- Embedded video, audio and interactive widgets are not shown in the reader; a link is.
- When the policy changes, `bin/manage resanitize` runs the stored HTML through the new policy.
  Tightening works on already sanitized content; loosening only affects content fetched afterwards.
- The gate is a spec over an XSS corpus (script tags, event handlers, `javascript:` and `data:` URLs
  with whitespace and entity tricks, SVG and MathML namespaces, `style` and `meta refresh`, forms,
  `iframe srcdoc`, `base`, unclosed and nested tags, and mutation-XSS cases that libxml2 and HTML5
  parse differently: `noscript`, `textarea`, `title` and comment tricks). The output must contain
  none of the forbidden elements, attributes or schemes, and must survive the round trip of pass 3.
