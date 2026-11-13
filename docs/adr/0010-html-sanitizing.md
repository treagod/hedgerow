# ADR-0010: Strict HTML sanitizing of all feed and extracted content

Status: Proposed (2026-11-12)

## Context
Feed content and extracted pages are attacker-controlled HTML that Hedgerow shows inside its own
origin, next to the user's session.

## Decision
- **One function**, `Fetching::Sanitizer.clean(html, base_url) : String`, is the only way content
  HTML enters the database. Templates output stored content with `|safe` in exactly one place, the
  reader partial. The raw input is never stored.
- Built on `straight-shoota/sanitize` (pinned by commit, as in the owner's other projects) with an
  allowlist, plus a lexbor pass for the rewrites below.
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
  `img src` becomes an image-proxy URL (ADR-0011) and gets `loading="lazy"` and `decoding="async"`.
  Images with a width or height of 1 or 0 are removed (tracking pixels). A video or frame embed from
  a known host is replaced by a plain link to it.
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
  `iframe srcdoc`, `base`, unclosed and nested tags). The output must contain none of the forbidden
  elements, attributes or schemes.
