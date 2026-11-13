# ADR-0016: One image, configuration by environment, Meridian for the owner's deploy

Status: Proposed (2026-11-12)

## Context
Anyone must be able to self-host Hedgerow. The owner deploys with Meridian on rootless Podman.

## Decision
- **One container image**, built from `Containerfile` (multi-stage, Alpine). It contains
  `/app/bin/server`, `/app/bin/manage`, templates, locales, collected assets and the Lucide cache.
  No Node, no compiler. It runs as a non-root user and writes only to `/app/data`.
- **Simplest install**: one container and one volume.
  `podman run -p 8000:8000 -v hedgerow-data:/app/data -e HEDGEROW_SECRET_KEY=… -e HEDGEROW_ALLOWED_HOSTS=…`
  gives SQLite, the inline worker (ADR-0007) and registration by invitation after the first user.
  On start the server applies pending migrations when `HEDGEROW_MIGRATE_ON_START` is `true`
  (default).
- **Configuration is environment variables only.** The complete list:

| Variable | Default | Meaning |
| --- | --- | --- |
| `HEDGEROW_SECRET_KEY` | none, required | Signs sessions and image URLs |
| `HEDGEROW_ALLOWED_HOSTS` | none, required | Comma-separated host names |
| `DATABASE_URL` | SQLite in `/app/data` | ADR-0005 |
| `DATABASE_PASSWORD` | unset | Password for a PostgreSQL URL without one |
| `HEDGEROW_REGISTRATION` | `invite` | `open`, `invite`, `closed` (ADR-0004) |
| `HEDGEROW_WORKER` | `inline` | `inline` or `external` (ADR-0007) |
| `HEDGEROW_MIGRATE_ON_START` | `true` | Apply migrations when the server starts |
| `HEDGEROW_FETCH_INTERVAL_MINUTES` | `30` | Base interval between fetches of a feed |
| `HEDGEROW_FETCH_CONCURRENCY` | `4` | Parallel fetches |
| `HEDGEROW_ALLOW_PRIVATE_NETWORKS` | `false` | ADR-0009 |
| `HEDGEROW_CONTACT_URL` | unset | Added to the User-Agent |
| `ASSETS_URL` | unset | Serve assets from another host |
| `PORT` | `8000` | Listen port |

- **Meridian** (`.meridian/deploy.example.yml` is committed, the real `deploy.yml` is git-ignored):
  role `web` (proxied, health check `/health`, `HEDGEROW_WORKER=external`) and role `worker`
  (`cmd: /app/bin/manage worker`), both from the same image. Two variants are documented:
  SQLite on a named volume mounted in both roles, and PostgreSQL as an accessory. Migrations run
  in a `before_start` hook with `HEDGEROW_MIGRATE_ON_START=false`. Secrets are prefixed
  `HEDGEROW_`, so they cannot collide with other apps on the host.
- Migrations stay backward-compatible for one release, because the old and the new web container
  and the worker share one database during a deploy.

## Consequences
- `README.md` documents three ways to run it: one container, `compose.yml` with PostgreSQL, and
  Meridian. Each is tested once by hand in Phase 1.6 and the result is recorded.
- Behind a proxy the client address comes from `X-Forwarded-For`; rate limiting uses
  `request.client_ip_address`, never the socket peer (ADR-0017).
- Images are tagged `localhost/hedgerow:latest` for Meridian, so `meridian rollback` is not safe;
  roll back by rebuilding the previous commit and deploying it.
