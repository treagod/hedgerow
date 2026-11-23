# ADR-0009: SSRF protection for every outbound request

Status: Accepted (2026-11-17)

Corrected 2026-11-23 (Phase 1.2): SafeHTTP writes the request and reads the response itself on the
checked socket instead of handing it to `HTTP::Client`, see point 3.

## Context
Hedgerow fetches URLs that users and feeds supply: feeds, discovery pages, article pages, images.
Any of them can point at the host's own network, directly, through a redirect, or through a DNS
name that resolves to a private address.

## Decision
There is exactly one way to make an outbound request: `Fetching::SafeHTTP`. Using `HTTP::Client`
anywhere else in `src/` fails a spec that greps for it.

For the first URL and for every redirect hop, `SafeHTTP`:
1. Accepts only `http` and `https`, and no credentials in the URL.
2. Resolves the host itself (`Socket::Addrinfo`) and rejects the request if **any** resolved address
   is not public. Not public means: unspecified (`0.0.0.0/8`, `::`), loopback (`127.0.0.0/8`,
   `::1`), private (`10/8`, `172.16/12`, `192.168/16`), link-local (`169.254/16`, `fe80::/10`),
   carrier-grade NAT (`100.64/10`), unique local (`fc00::/7`), multicast, broadcast, the
   documentation and benchmarking ranges, and IPv4-mapped or NAT64 forms of any of these.
   A host written as an IP literal (decimal, hex, octal, or bracketed IPv6) goes through the same
   check after parsing.
3. Connects to the address it just checked, not to the name: it opens the TCP socket to that IP,
   wraps it in TLS with the original host name for SNI and certificate verification, and writes the
   request and reads the response itself on that socket. It does not use `HTTP::Client`'s request
   loop, whose retry swallowed errors raised while reading the body and reconnected by host name.
   A DNS answer that changes between check and connect cannot be used.
4. Applies the limits from ADR-0008 (size, 5 redirects) and never follows a redirect on its own.
5. Enforces a **deadline per call**, covering DNS, connect, TLS, every redirect hop and the body:
   30 s for the worker's feed and page fetches, 10 s for anything inside a web request (subscribe
   and the whole discovery share one deadline, the lazy full-text frame, the image proxy), 60 s for
   AI requests (ADR-0022). Callers pass the deadline as a point in time, so several calls can share
   one budget.

**Private networks**: `HEDGEROW_ALLOWED_PRIVATE_NETWORKS` is a comma-separated allowlist of host
names and IP addresses or CIDR ranges (`nas.lan, 192.168.1.0/24, fd12:3456::/48`) for self-hosters
who read feeds on their own LAN. A resolved private address passes step 2 when it lies in a listed
range, or when the request's host name is listed. Default: empty. Always blocked, whatever the
list says: unspecified, loopback, link-local (which includes `169.254.169.254`) and the cloud
metadata addresses `fd00:ec2::254` and `100.100.100.200`. A listed name is allowed from any feed,
including through a redirect; the README says so.

The test suite does not set the variable: specs that use the local fixture server call
`SafeHTTP.allow_loopback_for_specs!(port)` (ADR-0020), which allows exactly that
`127.0.0.1:<port>` and raises outside the test environment. `bin/smoke-container` reaches its
fixture container through the allowlist (PLAN Phase 1.6).

The image proxy (ADR-0011) goes through the same client and is only reachable for signed-in users
with a signed URL, so it cannot be used as an open proxy.

## Consequences
- No connection reuse across requests; each fetch opens its own socket. Feed fetching is not
  latency-sensitive.
- The gate is a spec with one case per range above, plus: a public URL that redirects to
  `127.0.0.1`, a host name that resolves to a private address, an IP literal in each notation, a
  body larger than the limit, a listed CIDR and a listed name passing, loopback, link-local and
  metadata addresses refused even when listed, and a slow redirect chain stopped by the deadline.
- A reader cannot fetch a feed from the Hedgerow host itself through `127.0.0.1`; it must use the
  host's LAN address and list it.
