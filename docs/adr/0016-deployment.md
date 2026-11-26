# ADR-0016: One image, configuration by environment, Meridian for the owner's deploy

Status: Accepted (2026-11-17)

Corrected 2026-11-26 (Phase 1.6, owner's decision): `DATABASE_PASSWORD` is renamed
`HEDGEROW_DATABASE_PASSWORD`. Meridian passes a Podman secret to the container under its own name (no
rename step), so the unprefixed name would have broken the prefix rule below.

## Context
Anyone must be able to self-host Hedgerow. The owner deploys with Meridian on rootless Podman.

## Decision
- **One container image**, built from `Containerfile` (multi-stage, Alpine). It contains
  `/app/bin/server`, `/app/bin/manage`, templates, locales, collected assets, the Lucide cache and
  `tzdata`. No Node, no compiler. It runs as a non-root user and writes only to `/app/data`. It
  sets `MARTEN_ENV=production`.
- **Three ways to run it**, all with HTTPS by default (ADR-0024):
  1. `deploy/compose.yml`: Caddy with automatic certificates in front of Hedgerow and PostgreSQL.
     The recommended self-hosted install.
  2. **One container and one volume**, behind a TLS proxy the operator already has:
     `podman run -p 8000:8000 -v hedgerow-data:/app/data -e HEDGEROW_SECRET_KEY=…
     -e HEDGEROW_ALLOWED_HOSTS=… -e HEDGEROW_TRUSTED_PROXIES=…` gives SQLite and the inline worker
     (ADR-0007). Without a proxy it needs `HEDGEROW_INSECURE_HTTP=true`.
  3. **Meridian** (below).
  In each, the first admin is created with `bin/manage create_admin` (ADR-0004); registration is
  by invitation after that. On start the server applies pending migrations when
  `HEDGEROW_MIGRATE_ON_START` is `true` (default).
- **Configuration is environment variables only.** The complete list (variables read only by
  `deploy/compose.yml` are in ADR-0024; test-only variables such as `HEDGEROW_E2E` in ADR-0020):

| Variable | Default | Meaning |
| --- | --- | --- |
| `MARTEN_ENV` | `production` in the image, `development` in `bin/dev` | `development` and `test` are plain HTTP (ADR-0024) |
| `HEDGEROW_SECRET_KEY` | none, required in production | Signs sessions and image URLs; derives the AI key encryption key |
| `HEDGEROW_ALLOWED_HOSTS` | none, required in production | Comma-separated host names |
| `HEDGEROW_TRUSTED_PROXIES` | empty | IPs and CIDRs whose `X-Forwarded-For` / `-Proto` are believed (ADR-0017) |
| `HEDGEROW_INSECURE_HTTP` | `false` | Serve production over plain HTTP: no `Secure` cookies, no HSTS, warning at start (ADR-0024) |
| `DATABASE_URL` | SQLite in `/app/data` | ADR-0005 |
| `HEDGEROW_DATABASE_PASSWORD` | unset | Password for a PostgreSQL URL without one |
| `HEDGEROW_REGISTRATION` | `invite` | `open`, `invite`, `closed` (ADR-0004) |
| `HEDGEROW_WORKER` | `inline` | `inline` or `external` (ADR-0007) |
| `HEDGEROW_MIGRATE_ON_START` | `true` | Apply migrations when the server starts |
| `HEDGEROW_FETCH_INTERVAL_MINUTES` | `30` | Base interval between fetches of a feed |
| `HEDGEROW_FETCH_CONCURRENCY` | `4` | Parallel fetches |
| `HEDGEROW_ALLOWED_PRIVATE_NETWORKS` | empty | Hosts and CIDRs on the LAN that feeds may use (ADR-0009) |
| `HEDGEROW_KEEP_READ_DAYS` | `60` | Delete read entries unchanged for this long (ADR-0025) |
| `HEDGEROW_KEEP_UNREAD_DAYS` | `180` | Delete unread entries unchanged for this long (ADR-0025) |
| `HEDGEROW_MAX_SUBSCRIPTIONS` | `1000` | Subscriptions per user (ADR-0027) |
| `HEDGEROW_DEFAULT_TIME_ZONE` | `UTC` | Time zone of new accounts (ADR-0026) |
| `HEDGEROW_CONTACT_URL` | unset | Added to the User-Agent |
| `ASSETS_URL` | unset | Serve assets from another host |
| `PORT` | `8000` | Listen port |
| `HEDGEROW_AI` | `enabled` | Stage 4: `disabled` turns AI off (ADR-0022) |
| `HEDGEROW_AI_REQUESTS_PER_HOUR` | `60` | Stage 4: button requests per user (ADR-0022) |
| `HEDGEROW_AI_FILTER_ENTRIES_PER_DAY` | `200` | Stage 4: entries classified by smart filters per user and day, a budget of their own (ADR-0022) |

- **Meridian** (`.meridian/deploy.example.yml` is committed, the real `deploy.yml` is git-ignored):
  role `web` (proxied by Meridian's Caddy, health check `/health`, `HEDGEROW_WORKER=external`,
  `HEDGEROW_TRUSTED_PROXIES` preset for that Caddy, ADR-0024) and role `worker`
  (`cmd: /app/bin/manage worker`), both from the same image. Two variants are documented:
  SQLite on a named volume mounted in both roles, and PostgreSQL as an accessory. Migrations run
  in a `before_start` hook with `HEDGEROW_MIGRATE_ON_START=false`. Secrets are prefixed
  `HEDGEROW_`, so they cannot collide with other apps on the host.
- Migrations stay backward-compatible for one release, because the old and the new web container
  and the worker share one database during a deploy.

## Consequences
- `README.md` documents the three ways to run it. `bin/smoke-container` tests the single container
  and `deploy/compose.yml` automatically; the Meridian configs are validated with `meridian plan`
  and deployed by hand only when the owner asks. The Phase 1.6 gate record says, per way, "tested
  by smoke-container", "deployed <date>" or "not run".
- Behind a proxy the client address comes from `X-Forwarded-For` only when the proxy is listed in
  `HEDGEROW_TRUSTED_PROXIES`; rate limiting uses `request.client_ip_address`, never the socket
  peer directly (ADR-0017).
- Images are tagged `localhost/hedgerow:latest` for Meridian, so `meridian rollback` is not safe;
  roll back by rebuilding the previous commit and deploying it.
