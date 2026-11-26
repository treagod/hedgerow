# The `meridian-proxy` network has no fixed or documented subnet

## Problem

An app behind Meridian's Caddy needs to know which peer addresses are the proxy, so that it
believes `X-Forwarded-For` and `X-Forwarded-Proto` from Caddy and from nobody else (Rails'
`trusted_proxies`, Django's and Marten's forwarded-header settings, Hedgerow's
`HEDGEROW_TRUSTED_PROXIES`). Caddy reaches the app over the shared `meridian-proxy` network, so the
answer is that network's subnet. Meridian neither pins nor documents it:

- `src/quadlet/templates/network_file.ecr` writes only `NetworkName=<%= @name %>`, so Podman picks a
  free `/24` from its pool (usually `10.89.N.0/24`, a different `N` per host and per creation order).
- The fallback in `src/proxy/manager.cr` (`ensure_shared_proxy_network`) runs a plain
  `podman network create meridian-proxy`.
- No page under `docs/` names a range. `docs/guide/proxy-socket-upgrade.md` explains why the client
  address survives (socket activation) but not where Caddy's own requests come from.

So a `deploy.yml` cannot hold the value: it differs between hosts and changes if the network is
recreated. Trusting Podman's whole pool (`10.89.0.0/16`) also trusts every other Podman network on
the host.

## Expected

One of:

1. `meridian-proxy.network` gets a fixed, documented `Subnet=` (configurable, e.g. `proxy.subnet`,
   for hosts where the default collides), and the docs (proxy page and the Marten/Rails recipes) say
   "trust this range for forwarded headers".
2. Or Meridian exposes the subnet to apps, e.g. as an environment variable in every proxied
   container (`MERIDIAN_PROXY_SUBNET`) or a placeholder usable in `env.clear`.
3. Better still, Caddy gets a fixed, documented address on that network (`IP=` in its Quadlet unit),
   so an app can trust Caddy alone. The subnet also holds every other proxied app on the host, and
   an app that trusts the subnet believes forwarded headers from all of them. Caddy's current
   address is no substitute: it can change whenever Meridian recreates the Caddy container.

## Workaround in Hedgerow

`.meridian/deploy.example.yml` and `.meridian/deploy.postgres.example.yml` add a `before_start`
hook for the `web` role that reads the subnet on the host and stores it as the Podman secret the app
reads as an environment variable:

```yaml
- roles: [web]
  command: >-
    podman network inspect meridian-proxy --format '{{range .Subnets}}{{.Subnet}},{{end}}'
    | podman secret create --replace HEDGEROW_TRUSTED_PROXIES -
```

with `HEDGEROW_TRUSTED_PROXIES` under `env.secret`. It works because `deploy` does not check that
secrets exist before running hooks, but `meridian check` reports the secret missing until the first
deploy has run, and a value that is not secret ends up in the secret store. Hedgerow's README says
that other apps behind the same Caddy are trusted too.
