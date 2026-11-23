# ADR-0011: Images go through a signed proxy

Status: Accepted (2026-11-17). The owner asked for "image proxying or a clear ADR why not".

Corrected 2026-11-23 (Phase 1.2 review): the proxy buffers the image instead of streaming it
(owner's decision), see point 4.

## Context
Article images load from the publisher's server. Loaded directly they tell the publisher the
reader's IP address and when each article was read (many feeds carry tracking pixels), `http://`
images are blocked on an `https://` page, and the Content-Security-Policy would have to allow
images from anywhere, which is the easiest way for a sanitizer miss to leak data. In Stage 3,
same-origin images are also the ones a service worker can cache for offline reading.

## Decision
Proxy them.

- URL: `/img/<signature>/<base64url(original URL)>`. The signature is an HMAC-SHA256 of the URL with
  a key derived from the secret key (`hedgerow/image-proxy/v1`), truncated to 16 bytes, URL-safe
  base64. Stored HTML keeps the original URLs; `Reader::ImageURL` signs them when a page is
  rendered (ADR-0010). List thumbnails use the same helper on `entries.image_url`.
- `Reader::ImageProxyHandler`:
  1. requires a signed-in user and a valid signature, otherwise 404;
  2. fetches the original through `Fetching::SafeHTTP` (ADR-0009), 10 MB limit, 10 s deadline,
     sending no cookies and no referrer;
  3. answers only if the upstream `Content-Type` is `image/jpeg`, `image/png`, `image/gif`,
     `image/webp`, `image/avif` or `image/svg+xml`, otherwise 404;
  4. buffers the body (at most the 10 MB limit, in memory, never on disk) and then answers with `Cache-Control: private, max-age=604800, immutable`,
     `X-Content-Type-Options: nosniff` and
     `Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; sandbox`
     (an SVG opened directly cannot run script on our origin).
     Buffering keeps every upstream failure a clean 404, because nothing is sent before the fetch
     has finished; streaming would commit the status first. Revisit if memory becomes a measured
     problem.
- Nothing is stored on the server. The browser cache, and in Stage 3 the service worker, hold the
  images.
- The page's Content-Security-Policy is `img-src 'self' data:` (ADR-0017).

## Consequences
- Image traffic passes through the Hedgerow server. For a personal instance that is small; a large
  instance would add a caching proxy in front of `/img/`.
- Publishers see the server's address instead of the reader's. Images that need a referrer or
  cookies do not load; the reader shows the alt text and the link to the original article.
- No resizing, so a large hero image is downloaded at full size. Thumbnails in the list are scaled
  by CSS. A resizing step can be added later behind the same URL.
- Not chosen: loading images directly with `referrerpolicy="no-referrer"`. It is less code but keeps
  the IP leak, the mixed-content failures and the open `img-src`.
