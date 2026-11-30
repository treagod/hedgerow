import { expect, test, type Page, type TestInfo } from "@playwright/test";
import { checkA11y } from "./support/a11y";
import { openFresh, watchErrors } from "./support/contexts";
import { FIXTURES, addFixtureFeed } from "./support/feeds";
import { shot } from "./support/screenshots";

// Full text and the reader states (ADR-0012, PLAN Phase 2.2), in every project. Each test subscribes
// a fresh account to its own copy of spec/fixtures/feeds/fulltext.xml (the query makes it another
// feed), so no other test or project shares its entries. The inline worker of bin/e2e-server may
// extract an entry before the reader's frame does; either way the reader ends in the same state.

const scripted = (testInfo: TestInfo) => testInfo.project.use.javaScriptEnabled !== false;
const phone = (testInfo: TestInfo) => testInfo.project.use.viewport!.width < 768;
const state = (page: Page) => page.locator(".app-reader-state");
const copy = (page: Page) => page.locator(".reader-copy");
const ARTICLE = "pleached and staked like a woven fence"; // spec/fixtures/fulltext/article.html

const LABELS: Record<string, string> = {
  none: "Feed content",
  ok: "Full text",
  pending: "Full text is being loaded",
  waiting: "Full text could not be loaded yet; Hedgerow will try again later",
  paywalled: "Preview only: this article is behind a paywall",
  failed: "Full text could not be loaded",
  blocked: "Full text could not be loaded",
};
const FRAME = /\/entries\/\d+\/full-text/;
const label = (page: Page) => state(page).locator(".app-reader-state-label");

async function subscribe(page: Page, testInfo: TestInfo, tag: string): Promise<string> {
  return addFixtureFeed(page, `/feeds/fulltext.xml?p=${testInfo.project.name}-${tag}`);
}

// Opens the entry titled *title* from its feed's list, as a reader would.
async function open(page: Page, feed: string, title: string): Promise<void> {
  await page.goto(`/feeds/${feed}?show=all`);
  await page.locator(".article-preview", { hasText: title }).click();
  await expect(page.getByRole("heading", { level: 1, name: title })).toBeVisible();
}

// Waits for the reader to reach *expected* (and *text* as its label). While the entry is being
// loaded, the frame (or, without JavaScript, the reload link) extracts it; when the worker held the
// claim at that moment, the reader says it is being loaded and the reload link asks again.
async function settle(page: Page, expected: string, text = LABELS[expected]): Promise<void> {
  let first = true; // give the lazy frame its turn before asking again
  const reload = page.getByRole("link", { name: "Check again" });
  await expect(async () => {
    if (!first && (await reload.count())) await reload.click();
    first = false;
    await expect(state(page)).toHaveAttribute("data-state", expected, { timeout: 3_000 });
    await expect(label(page)).toHaveText(text, { timeout: 1_000 });
  }).toPass({ timeout: 30_000 });
}

// JavaScript only: opens *title* in a fresh copy of the feed with every frame request held, so the
// reader shows it being loaded while its lazy frame is on the way, and checks that the frame asked.
// The inline worker may extract a copy before the reader opens it (no `src` then): the next copy is
// tried. Returns the function that lets the requests go.
async function openHeld(page: Page, testInfo: TestInfo, tag: string, title: string): Promise<() => Promise<void>> {
  for (let attempt = 0; attempt < 3; attempt++) {
    let release = () => {};
    const held = new Promise<void>((resolve) => (release = resolve));
    let asked = false;
    await page.route(FRAME, async (route) => {
      asked = true;
      await held;
      await route.continue().catch(() => {}); // a request the page cancelled meanwhile
    });
    await open(page, await subscribe(page, testInfo, `${tag}-${attempt}`), title);
    if (await page.locator("turbo-frame.app-full-text[src]").count()) {
      await expect.poll(() => asked).toBe(true);
      return async () => {
        release();
        await expect(page.locator("turbo-frame.app-full-text")).toHaveAttribute("complete", "");
        await page.unroute(FRAME);
      };
    }
    release();
    await page.unroute(FRAME);
  }
  throw new Error("The worker extracted every copy before the reader opened it");
}

test("a summary-only feed shows the full text after the lazy frame loads", async ({ browser }, testInfo) => {
  const { context, page } = await openFresh(browser, testInfo, "fulltext-lazy");
  const done = watchErrors(page);
  const frames: string[] = [];
  page.on("request", (request) => FRAME.test(request.url()) && frames.push(request.url()));
  if (scripted(testInfo)) {
    const release = await openHeld(page, testInfo, "lazy", "Laying a hedge in the old way");
    await expect(label(page)).toHaveText(LABELS.pending);
    await expect(copy(page)).toContainText("The feed sends only this summary.");
    await release(); // the frame loads: no click
  } else {
    await open(page, await subscribe(page, testInfo, "lazy"), "Laying a hedge in the old way");
  }
  await settle(page, "ok");
  await expect(state(page)).toContainText("Full text");
  await expect(copy(page)).toContainText(ARTICLE);
  await expect(copy(page)).not.toContainText("The feed sends only this summary.");
  // The original's page stays one click away.
  await expect(state(page).getByRole("link", { name: "Open the original" })).toHaveAttribute("href", `${FIXTURES}/fulltext/article.html`);
  if (scripted(testInfo)) {
    expect(frames.length).toBeGreaterThan(0);
    expect(frames.every((url) => url.includes("next=%2Ffeeds%2F"))).toBe(true);
  }
  done();
  await context.close();
});

test("each reader state shows its label and the link to the original", async ({ browser }, testInfo) => {
  test.slow();
  const { context, page } = await openFresh(browser, testInfo, "fulltext-states");
  const done = watchErrors(page);
  const feed = await subscribe(page, testInfo, "states");
  const cases: [string, string, string, string][] = [
    ["ok", "Laying a hedge in the old way", "/fulltext/article.html", "reader-full-text"],
    ["none", "The whole story in the feed", "/fulltext/article.html?in=feed", "reader-feed-content"],
    ["paywalled", "Behind the paywall", "/fulltext/paywalled.html", "reader-paywalled"],
    ["paywalled", "Subscribers only", "/status/402?file=fulltext/article.html", "reader-paywalled-402"],
    ["failed", "A short note", "/fulltext/short.html", "reader-failed"],
    ["blocked", "Not for robots", "/fulltext/blocked/article.html", "reader-blocked"],
    ["pending", "Server trouble", "/status/503", "reader-waiting"], // tried once, waits 30 min for its retry
  ];
  for (const [expected, title, path, name] of cases) {
    await open(page, feed, title);
    await settle(page, expected, name === "reader-waiting" ? LABELS.waiting : LABELS[expected]);
    if (expected === "blocked") await expect(state(page)).toContainText("The site does not allow loading it automatically.");
    await expect(state(page).getByRole("link", { name: "Open the original" })).toHaveAttribute("href", `${FIXTURES}${path}`);
    await expect(page.locator("#reader-original")).toHaveAttribute("href", `${FIXTURES}${path}`);
    // Paywalled pages hold the article too; their text is never stored or shown (ADR-0012).
    if (expected === "ok") await expect(copy(page)).toContainText(ARTICLE);
    else if (expected !== "none") await expect(copy(page)).not.toContainText(ARTICLE);
    // "Load full text" where it can help: the feed's content and a failed attempt.
    await expect(page.getByRole("button", { name: "Load full text" })).toHaveCount(expected === "none" || expected === "failed" ? 1 : 0);
    await expect(page.getByRole("link", { name: "Check again" })).toHaveCount(0); // a waiting entry has none either
    await checkA11y(page, testInfo);
    await shot(page, testInfo, name);
  }

  // An entry being loaded, its frame still on the way: the feed content, the label, the reload link.
  if (scripted(testInfo)) {
    const release = await openHeld(page, testInfo, "states-pending", "Laying a hedge in the old way");
    await expect(label(page)).toHaveText(LABELS.pending);
    await expect(copy(page)).toContainText("The feed sends only this summary.");
    await expect(page.getByRole("link", { name: "Check again" })).toHaveCount(1);
    await checkA11y(page, testInfo);
    await shot(page, testInfo, "reader-loading");
    await release();
    await settle(page, "ok");
  }
  done();
  await context.close();
});

test("the focus stays in the reader after Load full text and Check again", async ({ browser }, testInfo) => {
  test.skip(!scripted(testInfo), "Without JavaScript each is a page load, which starts at the top");
  const { context, page } = await openFresh(browser, testInfo, "fulltext-focus");
  const done = watchErrors(page);
  await open(page, await subscribe(page, testInfo, "focus"), "The whole story in the feed");
  const load = page.getByRole("button", { name: "Load full text" });
  await load.focus();
  await page.keyboard.press("Enter");
  await expect(label(page)).toHaveText(LABELS.ok);
  await expect(page.locator("#reader-title")).toBeFocused();

  const release = await openHeld(page, testInfo, "focus-again", "Laying a hedge in the old way");
  await page.getByRole("link", { name: "Check again" }).focus();
  await page.keyboard.press("Enter");
  await release();
  await expect(label(page)).toHaveText(LABELS.ok);
  await expect(page.locator("#reader-title")).toBeFocused();
  done();
  await context.close();
});

test("the subscription's Full text setting changes what is loaded", async ({ browser }, testInfo) => {
  const { context, page } = await openFresh(browser, testInfo, "fulltext-setting");
  const done = watchErrors(page);
  const feed = await subscribe(page, testInfo, "setting");
  const title = "The whole story in the feed"; // over 1,000 characters in the feed: auto shows them

  await open(page, feed, title);
  await expect(state(page)).toHaveAttribute("data-state", "none");
  await expect(copy(page)).toContainText("This feed sends the whole article");

  await page.goto(`/feeds/${feed}/edit`);
  await expect(page.getByLabel("Full text")).toHaveValue("auto");
  await page.getByLabel("Full text").selectOption("always");
  await page.getByRole("button", { name: "Save" }).first().click();
  await expect(page.getByText("Saved.")).toBeVisible();
  await expect(page.getByLabel("Full text")).toHaveValue("always");

  await open(page, feed, title);
  await settle(page, "ok");
  await expect(copy(page)).toContainText(ARTICLE);

  // `never` is this reader's own: the stored text stays, but they see the feed's content until they
  // ask for it (owner's decision, 2026-11-29).
  await page.goto(`/feeds/${feed}/edit`);
  await page.getByLabel("Full text").selectOption("never");
  await page.getByRole("button", { name: "Save" }).first().click();
  await expect(page.getByText("Saved.")).toBeVisible();
  await open(page, feed, title);
  await expect(state(page)).toHaveAttribute("data-state", "none");
  await expect(copy(page)).toContainText("This feed sends the whole article");
  await expect(copy(page)).not.toContainText(ARTICLE);
  await expect(page.locator("turbo-frame.app-full-text[src]")).toHaveCount(0);
  await page.getByRole("button", { name: "Load full text" }).click();
  await expect(label(page)).toHaveText(LABELS.ok);
  await expect(copy(page)).toContainText(ARTICLE);
  done();
  await context.close();
});

test("the reading text is Source Serif 4, at most 710 px wide, 19.5 px from 768 px and 18 px on the phone", async ({ browser }, testInfo) => {
  const { context, page } = await openFresh(browser, testInfo, "fulltext-type");
  const feed = await subscribe(page, testInfo, "type");
  await open(page, feed, "Laying a hedge in the old way");
  await settle(page, "ok");
  const paragraph = copy(page).locator("p").first();
  // Retrying: right after the page arrives its stylesheet may not apply yet.
  await expect(paragraph).toHaveCSS("font-family", /^"Source Serif 4"/);
  await expect(paragraph).toHaveCSS("font-size", phone(testInfo) ? "18px" : "19.5px");
  const style = await paragraph.evaluate((p) => {
    const computed = getComputedStyle(p);
    return { size: computed.fontSize, lineHeight: computed.lineHeight };
  });
  expect(parseFloat(style.lineHeight) / parseFloat(style.size)).toBeCloseTo(1.76, 2);
  // The font file itself loaded (self-hosted, ADR-0015), not the Georgia fallback.
  const loaded = await page.evaluate(async () => {
    await document.fonts.ready;
    const families = Array.from(document.fonts)
      .filter((face) => face.status === "loaded")
      .map((face) => face.family.replace(/^["']|["']$/g, ""));
    return document.fonts.check('19.5px "Source Serif 4"') && families.includes("Source Serif 4");
  });
  expect(loaded, "Source Serif 4 did not load").toBe(true);
  expect((await copy(page).boundingBox())!.width).toBeLessThanOrEqual(710);
  await context.close();
});
