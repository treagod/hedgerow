# ADR-0015: Self-hosted fonts, Lucide icons

Status: Accepted (2026-11-17)

## Decision
**Fonts**
- Inter (UI), Fraunces (headlines, wordmark) and Source Serif 4 (article text) are all under the
  SIL Open Font License 1.1, which allows bundling and self-hosting. They ship as variable WOFF2
  files in `src/assets/fonts/`, latin and latin-ext subsets, with each font's `OFL.txt` beside it.
- Declared with `@font-face` in `tokens.css`, `font-display: swap`, and the fallbacks from the
  design system. The two fonts needed for first paint (Inter, Fraunces) are preloaded.
- No request to a font CDN or any other third party, in any page.

**Icons**
- Icons come from the `marten-lucide` shard (`treagod/marten-lucide`), a dependency in
  `shard.yml` (ADR-0002). Templates use `{% lucide "name" %}`; there are no inline SVG icons and no
  icon font. If the shard's API differs from what this ADR assumes, its README wins. Hedgerow does
  not copy or re-test the shard's code.
- The Lucide version is pinned exactly in `config/settings/base.cr` (1.37.0). Icons are downloaded by
  `bin/manage lucide sync` into a cache outside the repository; the image build runs the sync and
  copies the cache into the runtime image, as the shard's README describes.
- Icon mapping from the design demo: bookmark → `bookmark`, search → `search`, check → `check`,
  back arrow → `arrow-left`, list → `list`, grid → `layout-grid`. Sidebar: unread → `inbox`,
  starred → `bookmark`, today → `calendar`, all → `layers`, folder → `folder`, add feed → `plus`,
  feed problem → `triangle-alert`, settings → `settings`. Reader: open original → `external-link`,
  mark unread → `circle`.
- Amended 2026-11-25 (owner's request in Phase 1.5): starred → `star` in the sidebar and the
  reader (the bookmark under the name "Star" was misleading; "Star" is the app's word throughout);
  mark unread → `mail`, mark read → `mail-open` (the circle did not say "unread").
- An icon without `aria_label` is decorative. A button that shows only an icon has an
  `aria-label` on the button.
- The leaf mark and the illustrations are the project's own SVG files in
  `src/assets/illustrations/`.

## Consequences
- The repository gains about 1 MB of font files.
- A fresh checkout needs `bin/manage lucide sync` once before templates render; `bin/setup` does it.
