// Hedgerow's service worker (ADR-0021). Plain JavaScript; /sw.js puts `CONFIG` in front of it.
// Until the account boundary of Phase 3.2 it stores only what is public: fingerprinted assets,
// fonts and /offline. Pages and /img/ responses go to the network and are never stored.
// The cache name carries the build and the asset hash: a deploy brings a new name.
const STATIC = `hedgerow-${CONFIG.version}-static`
// Every cache a Hedgerow worker has made (3.1 also made -images and -pages); nothing else is touched.
const OURS = /^hedgerow-[0-9a-f]{16}-(static|images|pages)$/
const TIMEOUT = 4000
const ASSETS = new URL(CONFIG.assets, self.location).href
// Only same-origin requests: the CSP's connect-src 'self' also binds the worker's fetch.
const sameOrigin = (url) => new URL(url, self.location).origin === self.location.origin
const ignoreVary = { ignoreVary: true }

self.addEventListener("install", (event) => {
  const urls = [...CONFIG.precache, CONFIG.offline].filter(sameOrigin)
  event.waitUntil(caches.open(STATIC).then((cache) => cache.addAll(urls)).then(() => self.skipWaiting()))
})

// Deletes the older workers' caches, private ones included. skipWaiting() hands open tabs to this
// worker at once, so the newest previous static cache stays: a tab still showing the previous
// deploy's HTML loads that deploy's assets from it. Cache Storage lists names in creation order.
self.addEventListener("activate", (event) => {
  event.waitUntil(
    caches.keys().then((names) => {
      const old = names.filter((name) => OURS.test(name) && name !== STATIC)
      const previous = old.filter((name) => name.endsWith("-static")).at(-1)
      return Promise.all(old.filter((name) => name !== previous).map((name) => caches.delete(name)))
    })
  )
})

// Nothing else is answered by the worker; POST requests never are.
self.addEventListener("fetch", (event) => {
  const request = event.request
  if (request.method !== "GET" || !sameOrigin(request.url)) return

  if (request.mode === "navigate") {
    event.respondWith(page(request))
  } else if (request.url.startsWith(ASSETS)) {
    event.respondWith(asset(request))
  }
})

// Cache first. When the network no longer has the file (an older tab's asset URL after a deploy),
// the previous deploy's cache. Unfingerprinted development URLs stay fresh: the network comes first.
async function asset(request) {
  const cache = await caches.open(STATIC)
  const cached = await cache.match(request, ignoreVary)
  if (cached) return cached

  const response = await fetch(request).catch(() => null)
  if (!response?.ok) return (await caches.match(request, ignoreVary)) || response || Response.error()
  try {
    await cache.put(request, response.clone())
  } catch {
    // Storage full or evicted: the response still goes to the page.
  }
  return response
}

// The network; offline, or without an answer after 4 s, /offline at the URL asked for.
async function page(request) {
  const timeout = new Promise((resolve) => setTimeout(resolve, TIMEOUT, null))
  const response = await Promise.race([fetch(request), timeout]).catch(() => null)
  return response || (await (await caches.open(STATIC)).match(CONFIG.offline, ignoreVary)) || Response.error()
}
