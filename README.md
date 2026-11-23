# Hedgerow

Hedgerow is an RSS reader you host yourself. Several people can share one instance, each with their own feeds. It's written in Crystal with Marten, renders its pages on the server and runs on SQLite or PostgreSQL.

It isn't finished. I'm building it in phases, and `docs/PLAN.md` shows where it stands. The decisions behind it are in `docs/adr/`.

## Telling publishers who you are

Every request Hedgerow makes says `Hedgerow/<version> (feed reader)` in its User-Agent. If you set `HEDGEROW_CONTACT_URL`, the address goes in there too, so a publisher who sees your server in their logs can reach you:

```
HEDGEROW_CONTACT_URL=https://example.com/about
```

It's optional. A page about you or an e-mail link both work.

## Feeds on your own network

Hedgerow fetches any URL a user gives it. On a server that is a risk: a feed URL could point at your router, at a database next to Hedgerow, or at the metadata service of your cloud provider. So Hedgerow only connects to public addresses. It checks every address a host name resolves to, connects to the address it checked, and checks again on every redirect.

If a feed lives on your own network, on a NAS or a small home server, you have to allow it. List host names and networks, separated by commas:

```
HEDGEROW_ALLOWED_PRIVATE_NETWORKS=nas.lan,192.168.1.0/24,fd12:3456::/48
```

Think before you add something. What you list is reachable for every user of the instance, from any feed they add. That includes redirects: a feed on the internet can redirect to `nas.lan`, and Hedgerow will follow. Only list what you would let anyone with an account read.

Some addresses stay blocked whatever the list says: loopback (`127.0.0.0/8`, `::1`), link-local (`169.254.0.0/16`, `fe80::/10`), the unspecified address, and the cloud metadata addresses `fd00:ec2::254` and `100.100.100.200`.
