# Hedgerow

A self-hosted, multi-user RSS reader in Crystal and [Marten](https://martenframework.com):
server-rendered HTML with Turbo and Stimulus, SQLite or PostgreSQL, installable as a PWA, deployed
with [Meridian](https://meridian-deploy.dev/) or as a single container.

## Before you write code

1. Read every file in `docs/adr/`. They are the project's decisions; do not reopen them. If one
   turns out to be wrong, stop and say so instead of working around it.
2. Read `docs/ARCHITECTURE.md` (runtime, routes, data model) and your phase in `docs/PLAN.md`.
   You are assigned **one phase**. Work only on its checklist. The phase is done when its gate
   passes; tick the boxes you finished and write the gate record.

## Rules

- `docs/design-system/` is the visual reference (v0.2). Do not edit it from a phase; production
  CSS, fonts and illustrations live in `src/assets/`. Class prefix `app-`, not `forage-`.
- Server first: every page and action works as a plain link or form without JavaScript. Stimulus
  controllers only from the list in ADR-0002.
- Outbound HTTP only through `Fetching::SafeHTTP` (ADR-0009). Content HTML only through
  `Fetching::Sanitizer.clean` (ADR-0010); `|safe` only in `reader/_reader.html`.
- Every query for user data starts from `request.user` (`request.user.subscriptions…`), never from
  a bare id.
- Read, unread and star changes only through the `UserEntry` methods; the copied `feed_id` and
  `published_at` in `user_entries` only through `Feeds::Ingest` (ADR-0006, 0018).
- SQL must run on SQLite and PostgreSQL: the ORM first, raw SQL only in `src/apps/*/queries.cr`,
  backend-specific SQL only in `src/db/dialect.cr` (ADR-0005). No `execute_sql` in migrations.
- No network request inside a database transaction: fetch first, then write (ADR-0005).
- No user-visible text outside `src/locales/en.yml` and `de.yml` (ADR-0014).
- No inline `<script>` (except the nonce'd importmap), no `style="…"`, no `on…=` attributes
  (ADR-0017).
- For a client's IP, use `request.client_ip_address`, never `remote_ip_address`: behind a proxy
  the socket peer is the proxy.
- Never read request params in a template; read them in the handler and pass them in the context.
- Set model defaults in `before_validation`, not `before_create`: Marten checks NOT NULL columns
  before `before_create` runs.
- Every gate needs a spec or Playwright test that proves it (ADR-0020). Gates run on both
  databases with `bin/test-all`.
- Fixtures are synthetic or freely licensed. Real feeds and articles stay in the maintainer's private
  data directory outside the repository and never go into it.
- A bug or gap found in a dependency gets a patch in `src/ext/` (with a spec) and an issue draft in
  `docs/upstream/` plus a line in its README; the owner files them. Never open upstream issues or PRs.
- Podman and Docker: remove only containers, volumes, networks and images this session created,
  by name or ID checked first. Never `prune`, never remove by pattern or date, and never mount an
  existing volume into `run --rm` (it deletes anonymous volumes, even read-only). Other projects'
  data lives on the same machine.
- Don't edit `docs/agent-experiment.md`; the reviewer keeps the experiment log.
- Don't commit, push or deploy unless the owner asks in that session.

## Local setup

```bash
podman compose up -d        # PostgreSQL 18 on :5434 (hedgerow, hedgerow_test, hedgerow_e2e)
bin/setup                   # shards, lucide sync, tmp/, migrations (SQLite in ./tmp by default)
bin/manage create_admin you@example.test   # the only way to get the first admin (ADR-0004)
bin/dev                     # http://127.0.0.1:8000, /health answers "ok"
npm ci && npx playwright install chromium    # Node 20+, only for Playwright
bin/test-all                # specs on SQLite and PostgreSQL, then Playwright on both
```

`DATABASE_URL` selects the database (ADR-0005); the other variables are in ADR-0016.
`shards install` builds lexbor's C library in its postinstall; after `--skip-postinstall` run
`crystal lib/lexbor/src/ext/build_ext.cr`.

## Skills

- `marten-feature-generator`: a full vertical feature (models, handlers, templates, specs).
- `crystal-marten`: narrow edits to models, handlers, templates, settings.
- `marten-testing-debugging`: when a spec, migration or gate fails.
- `meridian-*`: only when Meridian itself needs a change. The example deploy configs live in
  `.meridian/`.

## Starting a phase

Each phase in `docs/PLAN.md` ends with the prompt for a fresh agent session. The general form:

> Implement Phase N of docs/PLAN.md. Read AGENTS.md, docs/ARCHITECTURE.md and the ADRs the phase
> lists first. Done when the Phase N gate passes; tick the boxes, write the gate record, and report
> what you ticked off and anything that blocked you. Do not commit.
