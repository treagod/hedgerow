# `meridian plan` leaves out keys it validates, and shows the wrong accessory secrets

## Problem

`meridian plan` is the offline way to see what a `deploy.yml` will do (`docs/reference/cli.md`:
"Every field … affects the output"). Several keys are parsed and validated but not printed, so a
clean plan does not show whether they are right:

- top-level `volumes:` (mounted into every app container): not printed at all;
- top-level `ports:`: not printed;
- `roles:` of a remote hook: the hook's command is printed, not which roles run it;
- accessory `secrets:`: `src/deploy/plan.cr` builds the accessory's list from
  `accessory.env.try(&.secret)` instead of `accessory.secrets`, so an accessory that mounts a secret
  (as the PostgreSQL recipe does with `POSTGRES_PASSWORD_FILE`) shows none.

Also, `README.md` says an accessory whose readiness cannot be inferred "fails at `plan`"; `plan`
prints `readiness: UNRESOLVED: …` and exits 0.

## Repro

`meridian plan --config .meridian/deploy.example.yml` (Hedgerow, SQLite variant): no line mentions
`hedgerow-data:/app/data`. `meridian plan --config .meridian/deploy.postgres.example.yml`: the
accessory `hedgerow-postgres` has `secrets: [HEDGEROW_DATABASE_PASSWORD]`, the plan shows no secret
for it. Seen with Meridian 0.1.0-alpha.3.

## Expected

The plan prints volumes, ports, each hook's roles and the accessory's `secrets:`; an unresolved
readiness exits non-zero, or the README says it does not.

## Workaround in Hedgerow

None needed; the Phase 1.6 gate record notes that `meridian plan` does not prove these keys, and a
first real deploy checks them by hand.
