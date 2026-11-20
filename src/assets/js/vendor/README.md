# Vendored JavaScript Libraries (ADR-0002)

Downloaded and pinned via `bin/manage importmap pin` (`marten-importmap`, `keep_cdn_urls = false`). No runtime CDN requests are made.

| Package | Version | Source URL | Local Path | License |
| --- | --- | --- | --- | --- |
| `@hotwired/turbo` | `8.0.23` | `https://ga.jspm.io/npm:@hotwired/turbo@8.0.23/dist/turbo.es2017-esm.js` | `hotwired/turbo.js` | MIT |
| `@hotwired/stimulus` | `3.2.2` | `https://ga.jspm.io/npm:@hotwired/stimulus@3.2.2/dist/stimulus.js` | `hotwired/stimulus.js` | MIT |

`stimulus-loading.js` is bundled by the `marten_stimulus` shard (`0.1.1`, MIT).
