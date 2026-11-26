# Third-Party Notices

Hedgerow is licensed under the GNU Affero General Public License v3.0 or later (`LICENSE`).
It ships with or builds against the following third-party components, each under its own license.

## Crystal Shards (`shard.lock`)

| Shard | Version | License | Copyright / Source |
| --- | --- | --- | --- |
| `db` (`crystal-db`) | `0.15.0` | MIT | Copyright (c) 2016 Brian J. Cardiff — https://github.com/crystal-lang/crystal-db |
| `i18n` | `0.2.2` | MIT | Copyright (c) 2020-2024 The Crystal I18n team — https://github.com/crystal-i18n/i18n |
| `importmap` | `0.2.0` | MIT | Copyright (c) 2025 Marvin Ahlgrimm — https://github.com/treagod/importmap |
| `lexbor` (Crystal bindings + bundled Lexbor C library) | `3.6.4` | MIT (bindings) / Apache-2.0 (Lexbor C library) | Copyright (c) 2016 Konstantin Makarchev; Lexbor C library Copyright (c) Alexander Borisov — https://github.com/kostya/lexbor |
| `marten` | `0.7.1+git.commit.b4937ace4f8daf7d177d31b9c0431bcb26164680` | MIT | Copyright (c) 2020-2026 Morgan Aubert — https://github.com/martenframework/marten |
| `marten_auth` | `0.2.1` | MIT | Copyright (c) 2022-2023 Marten Framework — https://github.com/martenframework/marten-auth |
| `marten_importmap` | `0.1.2` | MIT | Copyright (c) 2026 Marvin Ahlgrimm — https://github.com/treagod/marten-importmap |
| `marten_lucide` | `0.1.0+git.commit.91c21a97de206d2bb4dfe53a57c8a12b50a015ae` | MIT | Copyright (c) 2026 Marvin Ahlgrimm — https://github.com/treagod/marten-lucide |
| `marten_stimulus` (includes `stimulus-loading.js`) | `0.1.1` | MIT | Copyright (c) 2026 Marvin Ahlgrimm (loader adapted from `stimulus-rails`, MIT) — https://github.com/treagod/marten-stimulus |
| `marten_throttle` | `0.2.0` | MIT | Copyright (c) 2026 Marvin Ahlgrimm — https://github.com/treagod/marten-throttle |
| `marten_turbo` | `0.4.0+git.commit.98412c286ee4ef084e61d84df65a77bd8f2a2ac4` | MIT | Copyright (c) 2024 Marvin Ahlgrimm — https://github.com/treagod/marten-turbo |
| `msgpack` (`msgpack-crystal`) | `1.3.5` | MIT | Crystal Community — https://github.com/crystal-community/msgpack-crystal |
| `pg` (`crystal-pg`) | `0.31.0` | BSD-3-Clause | Copyright (c) 2015 Will Leinweber — https://github.com/will/crystal-pg |
| `sanitize` | `0.1.0+git.commit.c17d933fed22c6d3d615cca91a895166414389af` | Apache-2.0 | Johannes Müller (straight-shoota) — https://github.com/straight-shoota/sanitize |
| `sqlite3` (`crystal-sqlite3`) | `0.24.0` | MIT | Copyright (c) 2016 Brian J. Cardiff — https://github.com/crystal-lang/crystal-sqlite3 |

## Vendored JavaScript (`src/assets/js/vendor/`)

| Package | Version | License | Source |
| --- | --- | --- | --- |
| `@hotwired/turbo` | `8.0.23` | MIT | Copyright (c) 37signals LLC — https://github.com/hotwired/turbo |
| `@hotwired/stimulus` | `3.2.2` | MIT | Copyright (c) 37signals LLC — https://github.com/hotwired/stimulus |

## Fonts (`src/assets/fonts/`)

Each font ships with its complete SIL Open Font License 1.1 (`OFL.txt`) beside the WOFF2 files.

| Font | Version | License | Copyright / Source |
| --- | --- | --- | --- |
| Inter | `4.1` | SIL OFL 1.1 (`src/assets/fonts/inter/OFL.txt`) | Copyright (c) 2016 The Inter Project Authors — https://github.com/rsms/inter |
| Fraunces | `1.000` | SIL OFL 1.1 (`src/assets/fonts/fraunces/OFL.txt`) | Copyright 2018 The Fraunces Project Authors — https://github.com/undercasetype/Fraunces |
| Source Serif 4 | `4.005R` | SIL OFL 1.1 (`src/assets/fonts/source-serif-4/OFL.txt`) | Copyright 2014 - 2023 Adobe, with Reserved Font Name 'Source' — https://github.com/adobe-fonts/source-serif |

## Lucide Icons (`1.37.0`)

Downloaded at build time via `bin/manage lucide sync` from https://github.com/lucide-icons/lucide.

### License of Lucide 1.37.0 (ISC; MIT for the icons derived from Feather)

The complete `LICENSE` file of that release; Hedgerow uses several of the Feather-derived icons it lists.

> ISC License
>
> Copyright (c) 2026 Lucide Icons and Contributors
>
> Permission to use, copy, modify, and/or distribute this software for any
> purpose with or without fee is hereby granted, provided that the above
> copyright notice and this permission notice appear in all copies.
>
> THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
> WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
> MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
> ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
> WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
> ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
> OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
>
> ---
>
> The following Lucide icons are derived from the Feather project:
>
> airplay, alert-circle, alert-octagon, alert-triangle, aperture, arrow-down-circle, arrow-down-left, arrow-down-right, arrow-down, arrow-left-circle, arrow-left, arrow-right-circle, arrow-right, arrow-up-circle, arrow-up-left, arrow-up-right, arrow-up, at-sign, calendar, cast, check, chevron-down, chevron-left, chevron-right, chevron-up, chevrons-down, chevrons-left, chevrons-right, chevrons-up, circle, clipboard, clock, code, columns, command, compass, corner-down-left, corner-down-right, corner-left-down, corner-left-up, corner-right-down, corner-right-up, corner-up-left, corner-up-right, crosshair, database, divide-circle, divide-square, dollar-sign, download, external-link, feather, frown, hash, headphones, help-circle, info, italic, key, layout, life-buoy, link-2, link, loader, lock, log-in, log-out, maximize, meh, minimize, minimize-2, minus-circle, minus-square, minus, monitor, moon, more-horizontal, more-vertical, move, music, navigation-2, navigation, octagon, pause-circle, percent, plus-circle, plus-square, plus, power, radio, rss, search, server, share, shopping-bag, sidebar, smartphone, smile, square, table-2, tablet, target, terminal, trash-2, trash, triangle, tv, type, upload, x-circle, x-octagon, x-square, x, zoom-in, zoom-out
>
> The MIT License (MIT) (for the icons listed above)
>
> Copyright (c) 2013-present Cole Bemis
>
> Permission is hereby granted, free of charge, to any person obtaining a copy
> of this software and associated documentation files (the "Software"), to deal
> in the Software without restriction, including without limitation the rights
> to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
> copies of the Software, and to permit persons to whom the Software is
> furnished to do so, subject to the following conditions:
>
> The above copyright notice and this permission notice shall be included in all
> copies or substantial portions of the Software.
>
> THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
> IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
> FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
> AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
> LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
> OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
> SOFTWARE.

## License References

- **MIT License**: https://opensource.org/licenses/MIT
- **BSD-3-Clause License**: https://opensource.org/licenses/BSD-3-Clause
- **Apache License 2.0**: https://www.apache.org/licenses/LICENSE-2.0
- **SIL Open Font License 1.1**: https://scripts.sil.org/OFL
- **ISC License**: https://opensource.org/licenses/ISC
