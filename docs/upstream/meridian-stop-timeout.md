# App containers get Podman's 10-second stop timeout, with no way to change it

## Problem

`src/quadlet/templates/container_file.ecr` sets no `StopTimeout=`, so every app container (web
colours, other roles) is stopped with Podman's default of 10 seconds before it is killed. An app
that drains on SIGTERM for longer cannot finish: Hedgerow's worker lets a feed fetch run for up to
30 seconds (and waits 35 s for it) so it can store the result and release the feed's claim. Cut off
after 10 s, the claim stays until it expires (5 minutes) and that feed is fetched late. `deploy.yml`
has no key for it, and the image cannot carry a stop timeout (OCI image configs have only
`StopSignal`).

## Repro

Any role whose process needs more than 10 s after SIGTERM: `meridian deploy` (old colour drained and
stopped) or a host reboot kills it with SIGKILL after 10 s. Seen with Meridian 0.1.0-alpha.3 by
reading the template; not run on a server.

## Expected

A per-role (or per-service) `stop_timeout:` in `deploy.yml` that becomes `StopTimeout=` in the
Quadlet unit, documented next to the drain behaviour of blue/green deploys.

## Workaround in Hedgerow

None in the examples. The README says that Meridian stops containers after 10 s and that a fetch cut
off then is retried within 5 minutes. `deploy/compose.yml` sets `stop_grace_period: 40s`, the
README's `podman run` `--stop-timeout 40`.
