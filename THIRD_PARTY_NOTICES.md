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

### ISC License (Lucide Contributors)

> ISC License
>
> Copyright (c) for portions of Lucide are held by Cole Bemis 2013-2026 as part of Feather (MIT).
> All other copyright (c) for Lucide are held by Lucide Contributors 2026.
>
> Permission to use, copy, modify, and/or distribute this software for any purpose with or without fee is hereby granted, provided that the above copyright notice and this permission notice appear in all copies.
>
> THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.

## License References

- **MIT License**: https://opensource.org/licenses/MIT
- **BSD-3-Clause License**: https://opensource.org/licenses/BSD-3-Clause
- **Apache License 2.0**: https://www.apache.org/licenses/LICENSE-2.0
- **SIL Open Font License 1.1**: https://scripts.sil.org/OFL
- **ISC License**: https://opensource.org/licenses/ISC
