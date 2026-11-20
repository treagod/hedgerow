# ADR-0020: Tests prove the gates, on both databases and every breakpoint

Status: Accepted (2026-11-17)

## Decision
**Every gate in `docs/PLAN.md` is a command that passes or fails.** A box is ticked only when the
named spec or Playwright test exists and passes.

**Crystal specs** (`crystal spec`) for models, handlers, fetcher, parser, sanitizer, SSRF guard,
worker, OPML, i18n and security. Network access in specs goes only to a local fixture server
(`spec/support/fixture_server.cr`, `HTTP::Server` on 127.0.0.1 serving `spec/fixtures/`), with
`Fetching::SafeHTTP.allow_loopback_for_specs!(port)`: it allows exactly `127.0.0.1:<port>`, keeps
every other loopback and private address blocked, and raises unless `Marten.env.test?`. Host names
are resolved through a replaceable `SafeHTTP.resolver`, so specs need no DNS. No spec touches the
internet. The Playwright server runs with `MARTEN_ENV=test HEDGEROW_E2E=1`, which makes it call the
same method for the fixture server's port at boot; production settings never do.

**Both databases**: `bin/test-all` runs
1. `crystal spec` with `DATABASE_URL=sqlite://./tmp/test.db?…`,
2. `crystal spec` with `DATABASE_URL=postgres://hedgerow@localhost:5434/hedgerow_test`,
3. Playwright with the full project matrix below against a server on SQLite,
4. Playwright against a server on PostgreSQL with only the functional subset: the `desktop-light`
   and `no-js-desktop` projects, no screenshots. The layout and theme matrix does not depend on
   the database; queries, transactions and claims do.
It stops at the first failure and prints which backend failed. Specs that are specific to one
backend do not exist (ADR-0005).

**Playwright** (`e2e/`, TypeScript, run with `npx playwright test`; needs Node 20 or later)
- Projects: `desktop` 1440×900, `tablet` 1024×768, `phone` 390×844 with touch, each in `light`
  and `dark` (set through the user's theme setting, and once through `colorScheme` emulation with
  the setting on `system`). Boundary checks at 1199/1200 and 767/768 px assert the column count.
  Stage 3 adds `phone-webkit` (the phone suites in WebKit, the closest emulation of iOS Safari;
  real devices are still checked by hand, ADR-0021).
- One `no-js` project (`javaScriptEnabled: false`, desktop and phone) runs the core flow: sign in,
  add feed, open entry, star, mark unread, sign out.
- `@axe-core/playwright` runs on every page in the flow, in both themes, rule set `wcag2aa`; any
  violation fails. Exception: axe does not run in the `no-js` projects, because it hangs with
  JavaScript disabled (Chromium does not fire `setTimeout` inside `page.evaluate`); every page in
  that flow is also covered by axe in a JavaScript project (owner's decision, 2026-11-19).
  **Before Phase 1.0** the owner runs axe's `color-contrast` rule over
  `docs/design-system/demo.html` in both themes. Failing token pairs are fixed in the design system
  or listed in this ADR as known exceptions; otherwise every gate from Phase 1.0 on fails on them,
  and a phase may not edit the design system.
- Screenshots of each page in each project go to `tmp/screenshots/<project>/<page>.png`. They are
  for review, not compared pixel by pixel.
- The server under test runs with a seeded database and the fixture server as its only feed
  source.

**Fixtures** in the public repo are synthetic or freely licensed. Real articles from the spike stay
in the maintainer's private data directory outside the repository (ADR-0012).

## Consequences
- Node 20+ is a development dependency for Playwright only; the app has no Node runtime.
- The suite is slower than a single-database run. A phase may run one backend while iterating, but
  its gate is `bin/test-all`.
