import { expect, test, type Page } from "@playwright/test";
import { openAs, openDrawer, openFresh, watchErrors } from "./support/contexts";
import { addFixtureFeed } from "./support/feeds";

// The service worker of ADR-0021 (Phase 3.1), in Chromium with JavaScript, on desktop and phone.
test.beforeEach(({}, testInfo) => {
  test.skip(!["desktop-light", "phone-light"].includes(testInfo.project.name), "desktop-light and phone-light only");
});

const ASSET = /\/assets\//;
const IMAGE = /\/img\//;

// Loads *path* and waits until the service worker is active (it registers from the page).
async function registered(page: Page, path: string): Promise<void> {
  await page.goto(path);
  await page.evaluate(() => navigator.serviceWorker.ready.then(() => undefined));
}

const controlled = (page: Page) => page.evaluate(() => navigator.serviceWorker.controller !== null);
const cacheNames = (page: Page) => page.evaluate(() => caches.keys());
const cachedURLs = (page: Page) =>
  page.evaluate(async () => {
    const urls: string[] = [];
    for (const name of await caches.keys()) {
      for (const request of await (await caches.open(name)).keys()) urls.push(new URL(request.url).pathname);
    }
    return urls;
  });

test("the service worker registers and controls the page after a reload", async ({ browser }, testInfo) => {
  const { context, page } = await openAs(browser, testInfo, "theme");
  const done = watchErrors(page);
  await registered(page, "/unread");
  await page.reload();
  expect(await controlled(page)).toBe(true);
  const names = await cacheNames(page);
  expect(names).toEqual(expect.arrayContaining([expect.stringMatching(/^hedgerow-[0-9a-f]{16}-static$/)]));
  // /offline and what it needs are cached at install.
  expect(await cachedURLs(page)).toEqual(expect.arrayContaining(["/offline", expect.stringMatching(/\/css\/tokens\.css$/)]));
  done();
  await context.close();
});

test("assets come from the cache on the second load; pages and /img/ responses are never stored", async ({ browser }, testInfo) => {
  const { context, page } = await openFresh(browser, testInfo, "pwa-cache");
  await addFixtureFeed(page, "/feeds/shell.xml");
  await registered(page, "/all");
  await page.reload({ waitUntil: "networkidle" }); // controlled: fills the static cache
  const images = page.locator(".article-preview img");
  await expect(images.first()).toBeVisible();
  const urls = await cachedURLs(page);
  expect(urls).toEqual(expect.arrayContaining([expect.stringMatching(/\.js$/)]));
  // Until Phase 3.2's account boundary nothing private is stored (ADR-0021, Phase 3.1 review).
  expect(urls.filter((url) => IMAGE.test(url) || !(ASSET.test(url) || url === "/offline"))).toEqual([]);

  // What the worker itself asks the network for, and what the page gets.
  const fromNetwork: string[] = [];
  context.on("request", (request) => request.serviceWorker() && fromNetwork.push(request.url()));
  const answered: { url: string; worker: boolean }[] = [];
  page.on("response", (response) => answered.push({ url: response.url(), worker: response.fromServiceWorker() }));
  await page.reload({ waitUntil: "networkidle" });
  expect(fromNetwork).toContainEqual(expect.stringMatching(/\/all$/)); // the page itself: the network
  await expect(images.first()).toBeVisible();
  expect(await images.first().evaluate((img) => (img as HTMLImageElement).naturalWidth)).toBeGreaterThan(0);

  const assets = answered.filter(({ url }) => ASSET.test(url));
  expect(assets.length).toBeGreaterThan(0);
  expect(assets.filter(({ worker }) => !worker)).toEqual([]);
  expect(fromNetwork.filter((url) => ASSET.test(url))).toEqual([]);
  // /img/ is left to the browser: not answered by the worker.
  const proxied = answered.filter(({ url }) => IMAGE.test(url));
  expect(proxied.length).toBeGreaterThan(0);
  expect(proxied.filter(({ worker }) => worker)).toEqual([]);
  expect(await cachedURLs(page)).not.toContainEqual(expect.stringMatching(IMAGE));
  await context.close();
});

test("offline, a navigation gets /offline, a page opened before too", async ({ browser }, testInfo) => {
  const { context, page } = await openAs(browser, testInfo, "theme");
  await registered(page, "/unread");
  await page.reload(); // controlled
  await expect(page.getByRole("heading", { level: 1, name: "Unread" })).toBeVisible();

  await context.setOffline(true);
  for (const path of ["/unread", "/starred"]) {
    await page.goto(path);
    await expect(page.getByRole("heading", { level: 1, name: "You are offline" })).toBeVisible();
    await expect(page).toHaveURL(new RegExp(`${path}$`));
  }
  await expect(page.getByRole("link", { name: "Go to Unread" })).toBeVisible();
  // Styled from the cache: the canvas colour, not the browser's white.
  await expect(page.locator("body")).not.toHaveCSS("background-color", "rgba(0, 0, 0, 0)");
  expect(await cachedURLs(page)).not.toContain("/unread");

  await context.setOffline(false);
  await page.goto("/starred");
  await expect(page.getByRole("heading", { level: 1, name: "Starred" })).toBeVisible();
  await context.close();
});

test("a navigation that stalls gets /offline after 4 s", async ({ browser }, testInfo) => {
  const { context, page } = await openAs(browser, testInfo, "theme");
  await registered(page, "/unread");
  await page.reload(); // controlled
  await context.route("**/starred", () => {}); // accepted, never answered
  const started = Date.now();
  await page.goto("/starred", { timeout: 15_000 });
  await expect(page.getByRole("heading", { level: 1, name: "You are offline" })).toBeVisible();
  await expect(page).toHaveURL(/\/starred$/);
  expect(Date.now() - started).toBeGreaterThanOrEqual(3_900);
  await context.close();
});

test("after signing out, a private page opened before does not open offline", async ({ browser }, testInfo) => {
  const { context, page } = await openFresh(browser, testInfo, "pwa-sign-out");
  await registered(page, "/unread");
  await page.reload(); // controlled: the worker of 3.1 stored this copy
  await expect(page.getByRole("heading", { level: 1, name: "Unread" })).toBeVisible();

  const signedOut = page.waitForResponse((r) => r.url().endsWith("/sign-out"));
  if (await page.getByRole("button", { name: "Show feeds" }).isVisible()) await openDrawer(page);
  await page.locator("#sidebar").getByRole("button", { name: "Sign out" }).click();
  expect((await (await signedOut).allHeaders())["clear-site-data"]).toBe('"cache", "storage"');
  await expect(page).toHaveURL(/\/sign-in$/);
  await page.evaluate(() => navigator.serviceWorker.ready.then(() => undefined)); // registered again
  expect(await cachedURLs(page)).not.toContain("/unread");

  await context.setOffline(true);
  await page.goto("/unread");
  await expect(page.getByRole("heading", { level: 1, name: "You are offline" })).toBeVisible();
  await expect(page.getByRole("heading", { level: 1, name: "Unread" })).toHaveCount(0);
  await context.close();
});

test("a new worker deletes the older workers' caches, keeps the previous static one and other caches", async ({ browser }, testInfo) => {
  const { context, page } = await openAs(browser, testInfo, "theme");
  // The caches workers of earlier deploys left (3.1's stored pages and images), made before this page
  // registers a worker. The browser fetches a worker's script itself, so a test cannot swap /sw.js
  // on the way; spec/apps/pwa/service_worker_spec.cr proves the version follows build and assets.
  const older = "0123456789abcdef";
  const previous = "fedcba9876543210";
  const oldAsset = "/assets/css/old-deploy.0123456789ab.css";
  await page.goto("/health");
  await page.evaluate(
    async ({ older, previous, oldAsset }) => {
      for (const version of [older, previous]) {
        for (const kind of ["static", "images", "pages"]) {
          await (await caches.open(`hedgerow-${version}-${kind}`)).put(kind === "static" ? oldAsset : "/unread", new Response(version));
        }
      }
      await (await caches.open("another-tool")).put("/health", new Response("theirs"));
    },
    { older, previous, oldAsset }
  );
  expect(await cacheNames(page)).toHaveLength(7);

  await registered(page, "/unread");
  await expect.poll(async () => (await cacheNames(page)).filter((name) => name.includes(older))).toEqual([]);
  const names = await cacheNames(page);
  expect(names).toEqual(expect.arrayContaining([expect.stringMatching(/^hedgerow-[0-9a-f]{16}-static$/), `hedgerow-${previous}-static`, "another-tool"]));
  expect(names).not.toContain(`hedgerow-${previous}-pages`);
  expect(names).not.toContain(`hedgerow-${previous}-images`);
  expect(await cachedURLs(page)).not.toContain("/unread");

  // A tab with the previous deploy's HTML still gets that deploy's assets, which the server no longer has.
  await page.reload();
  expect(await controlled(page)).toBe(true);
  expect(await page.evaluate((url) => fetch(url).then((r) => r.text()), oldAsset)).toBe(previous);
  await context.close();
});
