# ADR-0024: HTTPS by default, plain HTTP only by opt-in

Status: Accepted (2026-11-17). HTTPS by default decided by the owner on 2026-11-17.

Corrected 2026-11-26 (Phase 1.6, owner's decision): Meridian neither pins nor documents the subnet of the
`meridian-proxy` network its Caddy uses, so there is no value to preset. The Meridian examples
write the host's actual subnet into the Podman secret `HEDGEROW_TRUSTED_PROXIES` in a `before_start`
hook (docs/upstream/meridian-proxy-subnet.md).

Corrected 2026-11-26 (Phase 1.6 review, owner's decision): `deploy/compose.yml` gives Caddy a fixed address in
the pinned subnet (`172.28.53.10`) and sets `HEDGEROW_TRUSTED_PROXIES` to that address, not to the
subnet, so no other container on the network (PostgreSQL) is believed. The Meridian examples keep
the `meridian-proxy` subnet: Caddy's address there changes when Meridian recreates its container,
and every page would answer 403 until the next deploy. The README says that other apps behind the
same Meridian Caddy are trusted too.

## Context
Session cookies, CSRF checks and the service worker (Stage 3) need HTTPS. Most self-hosters will
not configure a proxy by hand. A cookie marked `Secure` that a browser receives over plain HTTP is
dropped, so a misconfigured install fails silently at sign-in.

## Decision
**Ways to run it** (ADR-0016)
- `deploy/compose.yml` (self-hosting) runs Caddy in front of Hedgerow and gets certificates
  automatically. Compose variables, read only by that file: `HEDGEROW_DOMAIN` (required; also
  becomes `HEDGEROW_ALLOWED_HOSTS`), `HEDGEROW_HTTP_PORT` (default 80) and `HEDGEROW_HTTPS_PORT`
  (default 443). Hedgerow publishes no port of its own there. The file pins the compose network's
  subnet and sets `HEDGEROW_TRUSTED_PROXIES` to it (ADR-0017).
- The root `compose.yml` stays development-only: PostgreSQL on port 5434, no Caddy, no app.
- Meridian deploys use Meridian's Caddy. `.meridian/deploy*.example.yml` preset
  `HEDGEROW_TRUSTED_PROXIES` to the address range from which Meridian's proxy reaches the app; the
  value is taken from Meridian's docs and checked in Phase 1.6.
- The single container is documented as "put it behind TLS": the README names the variables a
  proxy needs (`HEDGEROW_TRUSTED_PROXIES`, `X-Forwarded-Proto`).

**In the app**
- `MARTEN_ENV=development` and `test` are always plain HTTP: no `Secure` flag, no HSTS, no check,
  no setting needed. Specs that test the production behaviour switch it on explicitly.
- Production: session and CSRF cookies are `Secure`; HTTPS responses carry
  `Strict-Transport-Security: max-age=31536000` (no `includeSubDomains`, no `preload`).
- A request is HTTPS when `X-Forwarded-Proto: https` comes from a trusted proxy (ADR-0017). The
  header from any other peer is removed before Marten reads it.
- A production request that is not HTTPS answers 403 with a page that names the two fixes (TLS
  proxy plus `HEDGEROW_TRUSTED_PROXIES`, or `HEDGEROW_INSECURE_HTTP`). `/health` is exempt, so
  health checks over plain HTTP work. The app never redirects to `https://` itself: behind an
  untrusted proxy that would loop.
- **Opt-out**: `HEDGEROW_INSECURE_HTTP=true` drops the `Secure` flag, HSTS and the 403. The server
  logs a warning at every start while it is set.

## Consequences
- `podman compose -f deploy/compose.yml up -d` with a domain pointing at the host is a complete
  HTTPS install.
- A single container reached directly on `http://host:8000` shows the 403 page until the operator
  chooses; nothing fails silently.
- `bin/smoke-container` runs the single container with `HEDGEROW_INSECURE_HTTP=true` and checks
  the warning and the 403 without it; the compose run uses `HEDGEROW_DOMAIN=localhost`, for which
  Caddy issues a certificate from its local CA, on ports 8080/8443.
