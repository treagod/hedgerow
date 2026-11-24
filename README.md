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

## Fetching feeds

Hedgerow fetches every feed someone follows, every 30 minutes by default, four at a time, and never two requests to the same host at once. A feed that fails waits longer each time, up to a day; a feed whose server answers 410 Gone is no longer fetched until someone presses "Try again" on its settings page.

```
HEDGEROW_FETCH_INTERVAL_MINUTES=30
HEDGEROW_FETCH_CONCURRENCY=4
```

By default the web process does the fetching itself. If you run more than one web process, or want fetching separate from serving pages, set `HEDGEROW_WORKER=external` on the web processes and run the worker as a process of its own:

```
bin/manage worker
```

One worker fetches at most 20 feeds, then waits 10 seconds. That keeps about 3,600 feeds on a 30-minute schedule, fewer when some hosts are slow. With more feeds, each one waits longer than the interval. "Fetch now" makes a feed due, and the worker fetches it in one of its next rounds.

"Never two requests to the same host at once" holds within one worker process. It does not hold across processes: during a deploy two web processes may both fetch, and so may two worker processes. A redirect can also lead to a host that another fetch is using at that moment. On SIGTERM a worker claims no new feeds and lets the fetches it started finish.

## How long entries stay

Once a day Hedgerow deletes what nobody needs any more: read entries after 60 days, unread entries after 180 days, counted from their last change. Starred entries stay for good. Feeds nobody follows go too.

```
HEDGEROW_KEEP_READ_DAYS=60
HEDGEROW_KEEP_UNREAD_DAYS=180
```

On SQLite the freed space goes back to the file system right away. A database created before that was switched on needs one full `bin/manage vacuum`; it blocks writes while it runs and needs free disk space the size of the database. On PostgreSQL there's nothing to do.

When a Hedgerow update changes what HTML it keeps from feeds, `bin/manage resanitize` cleans the stored entries again.

## Moving to or from another reader

Under Settings → Your data you can download your subscriptions as OPML, with your folders and the names you gave your feeds, and import an OPML file from another reader (at most 2 MB and 2,000 feeds, folders at most three levels deep). Imported feeds are fetched over the following minutes. Each user can follow up to 1,000 feeds (`HEDGEROW_MAX_SUBSCRIPTIONS`) and have up to 200 folders.
