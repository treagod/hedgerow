# ADR-0019: License

Status: Accepted (2026-11-13). Owner chose AGPL-3.0-or-later.

Corrected 2026-11-26 (Phase 1.6 review): Lucide licenses the icons derived from Feather under MIT
(Copyright Cole Bemis); `THIRD_PARTY_NOTICES.md` carries the complete `LICENSE` of the pinned
Lucide release, not only its ISC part.

## Context
Hedgerow is meant to be open source and self-hosted by anyone. What ships with it:

| Part | License | Obligation |
| --- | --- | --- |
| Hedgerow's own code, templates, CSS, design system, illustrations | the owner's choice below | |
| `Extraction::Readability`, a port of Mozilla Readability.js | Apache-2.0 (© 2010 Arc90 Inc, Mozilla) | Keep the notice in the file, state the changes, ship the license text |
| Inter, Fraunces, Source Serif 4 | SIL OFL 1.1 | Ship `OFL.txt` with the fonts; do not sell the fonts on their own |
| Lucide icons (downloaded at build time) | ISC | Ship the copyright notice in the image |
| Marten, marten-turbo, marten-stimulus, marten-auth, marten-throttle, marten-lucide, lexbor, crystal-pg, crystal-sqlite3 | MIT / BSD-3-Clause | Keep notices |
| `sanitize` | Apache-2.0 | Keep notices |
| Turbo, Stimulus (vendored JS) | MIT | Keep notices |

All of these can be combined with either option below.

## Decision
**AGPL-3.0-or-later.** A feed reader is mostly run as a hosted service. The AGPL makes anyone who
runs a modified Hedgerow for other people publish their changes, so improvements to the parts that
matter most here (sanitizer, SSRF guard, extractor) come back. FreshRSS uses the AGPL for the same
reason.

Alternative: **MIT**, as in the owner's other Marten projects. It is simpler and lets anyone reuse
pieces (the extractor, the sanitizer) in closed projects, at the cost of the above.

Either way:
- `LICENSE` holds the chosen license; `THIRD_PARTY_NOTICES.md` lists every row of the table above
  with its license text or a link to it; the container image copies both to `/app/`.
- The Readability port keeps its Apache-2.0 header and says it was modified.
- Contributions are accepted under the project license (inbound = outbound), no CLA.
