# ADR-0009: SSRF protection for every outbound request

Status: Proposed (2026-11-12)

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
   wraps it in TLS with the original host name for SNI and certificate verification, and hands the
   socket to `HTTP::Client`. A DNS answer that changes between check and connect cannot be used.
4. Applies the limits from ADR-0008 (time, size, 5 redirects) and never follows a redirect on its
   own.

`HEDGEROW_ALLOW_PRIVATE_NETWORKS=true` switches step 2 off for self-hosters who read feeds on their
own LAN. Default is `false`. The test suite does not set it: specs that use the local fixture server
call `SafeHTTP.allow_loopback_for_specs!(port)` (ADR-0020), which allows exactly that
`127.0.0.1:<port>` and raises outside the test environment.

The image proxy (ADR-0011) goes through the same client and is only reachable for signed-in users
with a signed URL, so it cannot be used as an open proxy.

## Consequences
- No connection reuse across requests; each fetch opens its own socket. Feed fetching is not
  latency-sensitive.
- The gate is a spec with one case per range above, plus: a public URL that redirects to
  `127.0.0.1`, a host name that resolves to a private address, an IP literal in each notation, and
  a body larger than the limit.
