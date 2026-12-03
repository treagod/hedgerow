import { expect, test, type Page, type TestInfo } from "@playwright/test";
import { openDrawer, openFresh, submitForm, watchErrors } from "./support/contexts";
import { addFixtureFeed, addFolder } from "./support/feeds";

// Reading actions (ADR-0003, ADR-0028, ADR-0002's `keyboard`), in every project. Every test changes
// read or star state, so each uses a fresh account.

const FIRST = "The quiet rewards of getting outside"; // the newest item of spec/fixtures/feeds/shell.xml
const SECOND = "A simpler system for thoughtful work";

const width = (testInfo: TestInfo) => testInfo.project.use.viewport!.width;
const phone = (testInfo: TestInfo) => width(testInfo) < 768;
const scripted = (testInfo: TestInfo) => testInfo.project.use.javaScriptEnabled !== false;
const count = (page: Page, list: string) => page.locator(`#sidebar a.nav-link[href="/${list}"] .nav-count`);
const card = (page: Page, title: string) => page.locator(".article-preview", { hasText: title });
const heading = (page: Page, name: string) => page.getByRole("heading", { level: 1, name });
const focusVisible = (page: Page, selector: string) => page.locator(selector).evaluate((el) => el.matches(":focus-visible"));
// Turbo 8.0.23 records a reader visit in the history with a visit of its own after rendering it
// (then `turbo:load`); a page-level form sent before that is cancelled by it
// (docs/upstream/turbo-frame-advance-abort.md). Call before the action, await after it.
const recorded = (page: Page) =>
  page.evaluate(() => new Promise<void>((resolve) => document.addEventListener("turbo:load", () => resolve(), { once: true })));

// A fresh account subscribed to shell.xml, with its newest entry open from *list*. In Unread a read
// entry leaves the list once another one is open (ADR-0003), so walking back and forth uses All.
async function openFirst(page: Page, list = "unread"): Promise<number> {
  await addFixtureFeed(page, "/feeds/shell.xml");
  await page.goto(`/${list}`);
  const unread = Number(await count(page, "unread").textContent());
  await card(page, FIRST).click();
  await expect(heading(page, FIRST)).toBeVisible();
  await expect(count(page, "unread")).toHaveText(String(unread - 1));
  return unread - 1;
}

test("star in the reader: the button is pressed and Starred counts it; pending and failure states", async ({ browser }, testInfo) => {
  const { context, page } = await openFresh(browser, testInfo, "star");
  const done = watchErrors(page);
  await openFirst(page);
  const star = page.getByRole("button", { name: "Star" });

  await expect(star).toHaveAttribute("aria-pressed", "false");
  await expect(count(page, "starred")).toHaveCount(0);
  await star.click();
  await expect(star).toHaveAttribute("aria-pressed", "true");
  await expect(count(page, "starred")).toHaveText("1");
  await expect(heading(page, FIRST)).toBeVisible();
  await page.reload();
  await expect(star).toHaveAttribute("aria-pressed", "true");

  // From the keyboard the focus stays on the button after Turbo replaced the reader.
  await star.focus();
  await page.keyboard.press("Enter");
  await expect(star).toHaveAttribute("aria-pressed", "false");
  await expect(count(page, "starred")).toHaveCount(0);
  if (scripted(testInfo)) {
    await expect(page.locator("#reader-star")).toBeFocused();
    expect(await focusVisible(page, "#reader-star")).toBe(true);
  }
  done();

  if (scripted(testInfo)) {
    // Pending: Turbo marks the form busy while the request runs.
    let release!: () => void;
    const held = new Promise<void>((resolve) => (release = resolve));
    await page.route("**/entries/*/star", async (route) => {
      await held;
      await route.continue();
    });
    await star.click();
    await expect(page.locator("form:has(#reader-star)")).toHaveAttribute("aria-busy", "true");
    release();
    await expect(star).toHaveAttribute("aria-pressed", "true");
    await expect(page.locator("form:has(#reader-star)")).not.toHaveAttribute("aria-busy", /./);
    await page.unroute("**/entries/*/star");

    // Failure: no answer at all shows the error line; the state stays as it was.
    await page.route("**/entries/*/unstar", (route) => route.abort());
    await expect(page.locator("#reader-action-error")).toBeHidden();
    await star.click();
    await expect(page.getByRole("alert")).toHaveText(/server could not be reached/);
    await expect(star).toHaveAttribute("aria-pressed", "true");
  }
  await context.close();
});

// Owner-reported after Phase 3.1: the reader frame's `autoscroll` (for a new article) also put a
// starred article back at its top. The phone taps the sticky button; elsewhere `s`, as the button
// has scrolled away.
test("star keeps the reader where it is scrolled to; a new article still opens at its top", async ({ browser }, testInfo) => {
  test.skip(!scripted(testInfo), "without JavaScript the answer is a new page");
  const { context, page } = await openFresh(browser, testInfo, "star-scroll");
  const done = watchErrors(page);
  await page.setViewportSize({ width: width(testInfo), height: 480 }); // long enough to scroll everywhere
  await openFirst(page, "all");
  const reader = page.locator(".app-reader");
  const star = page.locator("#reader-star");
  const middle = await reader.evaluate((el) => (el.scrollTop = Math.round((el.scrollHeight - el.clientHeight) / 2)));
  expect(middle).toBeGreaterThan(100);

  for (const pressed of ["true", "false"]) {
    if (phone(testInfo)) await star.click();
    else await page.keyboard.press("s");
    await expect(star).toHaveAttribute("aria-pressed", pressed);
    // Counted in the sidebar after the reader rendered and the focus came back.
    if (pressed === "true") await expect(count(page, "starred")).toHaveText("1");
    else await expect(count(page, "starred")).toHaveCount(0);
    expect(await reader.evaluate((el) => el.scrollTop)).toBe(middle);
  }

  await page.keyboard.press("j");
  await expect(heading(page, SECOND)).toBeVisible();
  await expect.poll(() => reader.evaluate((el) => el.scrollTop)).toBe(0);
  done();
  await context.close();
});

// Owner-reported after Phase 3.1: a starred card says so in every list but Starred, also when the
// article was starred in the reader and the list was not loaded again (with JavaScript).
test("a starred card shows a star in the list, also right after starring in the reader", async ({ browser }, testInfo) => {
  const { context, page } = await openFresh(browser, testInfo, "star-marker");
  const done = watchErrors(page);
  await openFirst(page, "all");
  const marker = card(page, FIRST).locator(".app-card-star");
  const back = async () => {
    if (phone(testInfo)) await page.getByRole("link", { name: "Back to the list" }).click();
    await expect(card(page, FIRST)).toBeVisible();
  };
  await expect(marker).toBeHidden();
  await page.getByRole("button", { name: "Star" }).click();
  await expect(page.locator("#reader-star")).toHaveAttribute("aria-pressed", "true");
  await back();
  await expect(marker).toBeVisible();
  await expect(marker).toContainText("Starred"); // its text alternative
  await expect(card(page, SECOND).locator(".app-card-star")).toBeHidden();

  // Server-rendered the same after a reload; Starred itself has no marker.
  await page.goto("/all");
  await expect(marker).toBeVisible();
  await page.goto("/starred");
  await expect(card(page, FIRST)).toBeVisible();
  await expect(page.locator(".app-card-star")).toHaveCount(0);

  // Unstarred in the reader, the marker goes.
  await page.goto("/all");
  await card(page, FIRST).click();
  await page.getByRole("button", { name: "Star" }).click();
  await expect(page.locator("#reader-star")).toHaveAttribute("aria-pressed", "false");
  await back();
  await expect(marker).toBeHidden();
  done();
  await context.close();
});

test("unstar in Starred keeps the article open and hides its card; starred again, the card is back", async ({ browser }, testInfo) => {
  const { context, page } = await openFresh(browser, testInfo, "unstar");
  const done = watchErrors(page);
  await openFirst(page);
  const star = page.getByRole("button", { name: "Star" });
  await star.click();
  await expect(star).toHaveAttribute("aria-pressed", "true");

  await page.goto("/starred");
  await card(page, FIRST).click();
  await expect(heading(page, FIRST)).toBeVisible();
  const url = page.url();
  // `hidden`, not visibility: on the phone the whole list is out of sight while the reader is open.
  await expect(card(page, FIRST)).not.toHaveAttribute("hidden", /.*/);
  await star.click();
  await expect(star).toHaveAttribute("aria-pressed", "false");
  await expect(card(page, FIRST)).toHaveAttribute("hidden", "");
  await expect(count(page, "starred")).toHaveCount(0);
  await expect(heading(page, FIRST)).toBeVisible();
  expect(page.url()).toBe(url);
  // It was the only starred article: the list says so (the phone shows the list after the back link).
  const nothing = page.getByRole("heading", { name: "Nothing starred yet" });
  if (!phone(testInfo)) await expect(nothing).toBeVisible();

  await star.click();
  await expect(star).toHaveAttribute("aria-pressed", "true");
  await expect(card(page, FIRST)).not.toHaveAttribute("hidden", /.*/);
  await expect(count(page, "starred")).toHaveText("1");
  await expect(nothing).toBeHidden();

  // The same after a reload: the server renders the card hidden, and starring shows it again.
  await star.click();
  await expect(card(page, FIRST)).toHaveAttribute("hidden", "");
  await page.reload();
  await expect(heading(page, FIRST)).toBeVisible();
  await expect(card(page, FIRST)).toHaveAttribute("hidden", "");
  if (!phone(testInfo)) await expect(nothing).toBeVisible();
  await star.click();
  await expect(card(page, FIRST)).not.toHaveAttribute("hidden", /.*/);
  await expect(nothing).toBeHidden();
  done();
  await context.close();
});

test("the list header's and the reader's icon buttons show their label as a tooltip", async ({ browser }, testInfo) => {
  test.skip(phone(testInfo), "no pointer to hover with on the phone");
  const { context, page } = await openFresh(browser, testInfo, "tooltip");
  const done = watchErrors(page);
  await openFirst(page);
  // Shown means generated and visible: before the stylesheet applies there is no tooltip at all.
  const tip = (selector: string) =>
    page.locator(selector).evaluate((el) => {
      const after = getComputedStyle(el, "::after");
      return { text: after.content, shown: after.content !== "none" && after.display !== "none" && after.visibility === "visible" && after.opacity === "1" };
    });
  // The key is part of the tooltip only where the keys work.
  const star = scripted(testInfo) ? '"Star · s"' : '"Star"';

  await expect.poll(() => tip("#reader-star")).toEqual({ text: star, shown: false });
  // During the hover delay the tooltip has no box yet (a touch on a hover device would highlight it).
  const display = (selector: string) => page.locator(selector).evaluate((el) => getComputedStyle(el, "::after").display);
  await page.locator("#reader-star").hover();
  expect(await display("#reader-star")).toBe("none");
  await expect.poll(() => tip("#reader-star")).toEqual({ text: star, shown: true });
  await page.locator(".app-list-actions button[popovertarget]").hover();
  await expect.poll(() => tip(".app-list-actions button[popovertarget]")).toEqual({ text: '"Mark all read"', shown: true });
  expect((await tip("#reader-star")).shown).toBe(false);

  // Keyboard focus shows it at once. Without a touch screen it fades out on blur.
  await page.locator("#reader-read").focus();
  await page.keyboard.press("Shift+Tab");
  await page.keyboard.press("Tab");
  await expect.poll(() => tip("#reader-read")).toMatchObject({ shown: true });
  const blurred = await page.locator("#reader-read").evaluate((el) => {
    (el as HTMLElement).blur();
    return getComputedStyle(el, "::after").display;
  });
  expect(blurred).toBe("block");

  // With reduced motion the delay stays, and still without a box.
  await page.emulateMedia({ reducedMotion: "reduce" });
  await page.mouse.move(0, 0);
  await page.locator(".app-list-actions button[popovertarget]").hover();
  expect(await display(".app-list-actions button[popovertarget]")).toBe("none");
  await expect.poll(() => tip(".app-list-actions button[popovertarget]")).toEqual({ text: '"Mark all read"', shown: true });
  done();
  await context.close();
});

test("mark unread goes back to the list, where the card is unread again", async ({ browser }, testInfo) => {
  const { context, page } = await openFresh(browser, testInfo, "unread");
  const done = watchErrors(page);
  const unread = await openFirst(page);
  await page.getByRole("button", { name: "Mark unread" }).click();
  await expect(page).toHaveURL(/\/unread$/);
  await expect(heading(page, "Unread")).toBeVisible();
  await expect(card(page, FIRST)).not.toHaveClass(/is-read/);
  await expect(card(page, FIRST).locator(".unread-dot")).toHaveCount(1);
  await expect(card(page, FIRST)).not.toHaveAttribute("aria-current", /./);
  await expect(count(page, "unread")).toHaveText(String(unread + 1));
  await expect(page.locator(".app-app")).toHaveAttribute("data-mobile-view", "list");
  done();
  await context.close();
});

test("mark all read asks in a popover, then marks the list read", async ({ browser }, testInfo) => {
  const { context, page } = await openFresh(browser, testInfo, "mark-all");
  const done = watchErrors(page);
  await addFixtureFeed(page, "/feeds/shell.xml");
  await page.goto("/unread");
  const button = page.locator(".app-list-actions").getByRole("button", { name: "Mark all read" });
  const popover = page.locator("#mark-read-confirm");
  const open = () => popover.evaluate((el) => el.matches(":popover-open"));

  await button.click();
  await expect(popover).toBeVisible();
  expect(await open()).toBe(true); // the platform's popover: no JavaScript needed
  await expect(popover).toContainText("Mark every article in “Unread” as read?");
  await popover.getByRole("button", { name: "Cancel" }).click();
  await expect(popover).toBeHidden();
  await expect(page.locator(".article-preview").first()).toBeVisible();

  await button.click();
  await popover.getByRole("button", { name: "Mark all read" }).click();
  await expect(page).toHaveURL(/\/unread$/);
  await expect(page.getByRole("heading", { name: "All caught up" })).toBeVisible();
  await expect(count(page, "unread")).toHaveCount(0);
  done();
  await context.close();
});

test("a star answer that arrives after the reader moved on does not bring the old article back", async ({ browser }, testInfo) => {
  test.skip(!scripted(testInfo), "a Turbo frame race");
  const { context, page } = await openFresh(browser, testInfo, "late-star");
  const done = watchErrors(page);
  await openFirst(page, "all");
  let release!: () => void;
  const held = new Promise<void>((resolve) => (release = resolve));
  await page.route("**/entries/*/star", async (route) => {
    await held;
    await route.continue();
  });
  await page.locator("#reader-star").click();
  await expect(page.locator("form:has(#reader-star)")).toHaveAttribute("aria-busy", "true");
  await page.keyboard.press("j"); // on to the next article while the star is on its way
  await expect(heading(page, SECOND)).toBeVisible();
  const url = page.url();
  const answered = page.evaluate(() => new Promise((resolve) => document.addEventListener("turbo:submit-end", resolve, { once: true })));
  release();
  await answered;
  await expect(count(page, "starred")).toHaveText("1"); // the star counts
  await expect(heading(page, SECOND)).toBeVisible(); // but the reader stays where it went
  expect(page.url()).toBe(url);
  await expect(page.locator("#reader-star")).toHaveAttribute("aria-pressed", "false"); // SECOND's own state
  done();
  await page.unrouteAll({ behavior: "ignoreErrors" });
  await context.close();
});

test("an error answer that is no page shows the reader's error line", async ({ browser }, testInfo) => {
  test.skip(!scripted(testInfo), "without JavaScript the browser shows the answer itself");
  const { context, page } = await openFresh(browser, testInfo, "bad-gateway");
  const done = watchErrors(page, /\/entries\/\d+\/star$/);
  await openFirst(page);
  await page.route("**/entries/*/star", (route) => route.fulfill({ status: 502, contentType: "text/plain", body: "Bad gateway" }));
  await page.locator("#reader-star").click();
  await expect(page.getByRole("alert")).toHaveText(/server could not be reached/);
  await expect(page.locator("#reader-star")).toHaveAttribute("aria-pressed", "false");
  await expect(heading(page, FIRST)).toBeVisible();
  done();
  await context.close();
});

test("an article opened past the first page keeps its card when that page loads later", async ({ browser }, testInfo) => {
  test.skip(!scripted(testInfo) || phone(testInfo), "a lazy frame beside the reader");
  const { context, page } = await openFresh(browser, testInfo, "page-boundary");
  const done = watchErrors(page);
  await addFixtureFeed(page, "/feeds/many.xml"); // 50 rows, the newest 10 unread
  // All 50 unread: a page of 30, then 20.
  const token = (await (await page.request.get("/all")).text()).match(/name="csrftoken" value="([^"]+)"/)![1];
  for (let next: string | undefined = "/all"; next; ) {
    const html = await (await page.request.get(next)).text();
    for (const [, entry] of html.matchAll(/href="\/all\/entries\/(\d+)"/g)) {
      const response = await page.request.post(`/entries/${entry}/unread`, { form: { csrftoken: token }, maxRedirects: 0 });
      expect(response.status()).toBe(302);
    }
    next = html.match(/href="(\/all\?before=\d+,\d+)"/)?.[1];
  }
  await page.goto("/unread");
  const cards = page.locator(".article-preview");
  await expect(cards).toHaveCount(30);
  // The second page waits until the reader has moved past the first.
  let release!: () => void;
  const held = new Promise<void>((resolve) => (release = resolve));
  await page.route(/\/unread\?before=/, async (route) => {
    await held;
    await route.continue().catch(() => {}); // a request Turbo cancelled has no route left to go on
  });
  await cards.nth(29).click();
  await expect(page.locator("#reader-title")).toBeVisible();
  const thirtieth = page.url();
  await page.keyboard.press("j"); // the 31st, which opening marks read: Unread keeps it only as the open entry
  await expect(page).not.toHaveURL(thirtieth);
  const open = new URL(page.url()).pathname;
  release();
  await page.locator("#article_list").evaluate((list) => list.scrollTo(0, list.scrollHeight));
  await expect(page.locator(`a.article-preview[href="${open}"]`)).toHaveAttribute("aria-current", "true");
  done();
  // A held request Turbo cancelled stays open and would make close() wait for it.
  await page.unrouteAll({ behavior: "ignoreErrors" });
  await context.close();
});

test("mark all read after moving on in the reader returns to the article open now", async ({ browser }, testInfo) => {
  test.skip(!scripted(testInfo) || phone(testInfo), "the list header beside the reader");
  const { context, page } = await openFresh(browser, testInfo, "mark-all-return");
  const done = watchErrors(page);
  await addFixtureFeed(page, "/feeds/shell.xml");
  await page.goto("/all");
  const first = (await card(page, FIRST).getAttribute("href"))!;
  await page.goto(first); // a deep link, then a frame visit
  const visit = recorded(page);
  await page.keyboard.press("j");
  await expect(heading(page, SECOND)).toBeVisible();
  await visit;
  const second = new URL(page.url()).pathname;
  await page.locator(".app-list-actions").getByRole("button", { name: "Mark all read" }).click();
  await page.locator("#mark-read-confirm").getByRole("button", { name: "Mark all read" }).click();
  await expect(count(page, "unread")).toHaveCount(0); // the visit after the form has rendered
  await expect(page).toHaveURL((url) => url.pathname === second);
  await expect(heading(page, SECOND)).toBeVisible();
  done();
  await context.close();
});

test("the next page loads on scrolling, or from Load more without JavaScript", async ({ browser }, testInfo) => {
  const { context, page } = await openFresh(browser, testInfo, "pages");
  const done = watchErrors(page);
  const id = await addFixtureFeed(page, "/feeds/many.xml"); // 50 rows: a page of 30, then 20
  await page.goto(`/feeds/${id}?show=all`);
  const cards = page.locator(".article-preview");
  await expect(cards).toHaveCount(30);
  const more = page.getByRole("link", { name: "Load more" });

  if (scripted(testInfo)) {
    await page.locator(".app-list-more").scrollIntoViewIfNeeded();
    await expect(cards).toHaveCount(50);
    await expect(more).toHaveCount(0);
    // The loaded cards stack in the list like the first page's, inside the list's width.
    const list = (await page.locator("#article_list").boundingBox())!;
    const [first, second] = [(await cards.nth(30).boundingBox())!, (await cards.nth(31).boundingBox())!];
    expect(second.y).toBeGreaterThanOrEqual(first.y + first.height);
    expect(first.x).toBeGreaterThanOrEqual(list.x);
    expect(first.x + first.width).toBeLessThanOrEqual(list.x + list.width + 1);
    expect(await page.locator("#article_list").evaluate((el) => el.scrollWidth - el.clientWidth)).toBeLessThanOrEqual(0);
    await expect(page).toHaveURL(new RegExp(`/feeds/${id}\\?show=all$`)); // the page itself did not change
  } else {
    await more.click();
    await expect(page).toHaveURL(new RegExp(`/feeds/${id}\\?before=\\d+,\\d+&show=all$`));
    await expect(cards).toHaveCount(20);
    await expect(more).toHaveCount(0);
  }
  // Each card once.
  const hrefs = await cards.evaluateAll((links) => links.map((link) => link.getAttribute("href")));
  expect(new Set(hrefs).size).toBe(hrefs.length);
  done();
  await context.close();
});

test("the reader's previous and next links follow the list's order, shown on the phone only", async ({ browser }, testInfo) => {
  const { context, page } = await openFresh(browser, testInfo, "neighbours");
  const done = watchErrors(page);
  await openFirst(page, "all");
  if (!phone(testInfo)) {
    // Beside the list, the list is the way on; j and k still follow the links (the keys test).
    await expect(page.locator("#reader-next")).toBeAttached();
    await expect(page.locator("#reader-next")).toBeHidden();
    done();
    await context.close();
    return;
  }
  await expect(page.getByRole("link", { name: "Previous article" })).toHaveCount(0);
  // Idle, a toolbar link is the one 40 px box of its button and its tooltip has no box: Chrome on
  // Android highlights a tapped link over the boxes of its positioned descendants as well, so a
  // hidden but laid-out tooltip showed as a second highlight below the toolbar.
  // Polled: right after a page load without JavaScript the stylesheet may not have applied yet.
  const idleToolbar = () => expect.poll(() => page.locator(".app-reader-actions .icon-button").evaluateAll((buttons) =>
    buttons.filter((el) => {
      const rects = [...el.getClientRects()];
      return rects.length === 1 && rects[0].width === 40 && rects[0].height === 40 && getComputedStyle(el, "::after").display === "none";
    }).length === buttons.length && buttons.length >= 3)).toBe(true);
  await idleToolbar();
  await page.getByRole("link", { name: "Next article" }).tap();
  await expect(heading(page, SECOND)).toBeVisible();
  await idleToolbar(); // the toolbar the tap brought in, too
  await page.getByRole("link", { name: "Previous article" }).click();
  await expect(heading(page, FIRST)).toBeVisible();
  await expect(page).toHaveURL(/\/all\/entries\/\d+$/);

  if (scripted(testInfo)) {
    // From the keyboard the focus stays on the link that took the reader on.
    await page.locator("#reader-next").focus();
    await page.keyboard.press("Enter");
    await expect(heading(page, SECOND)).toBeVisible();
    await expect(page.locator("#reader-next")).toBeFocused();
    expect(await focusVisible(page, "#reader-next")).toBe(true);
    // The keyboard focus still shows the tooltip, just below the button, from its right edge.
    const tooltip = () => page.locator("#reader-next").evaluate((el) => {
      const style = getComputedStyle(el, "::after");
      return { display: style.display, opacity: style.opacity, top: style.top, right: style.right, content: style.content };
    });
    await expect.poll(tooltip).toEqual({ display: "block", opacity: "1", top: "44px", right: "0px", content: '"Next article · j"' });
    // On a touch screen the tooltip's box goes at once when the focus leaves, not after a fade.
    const blurred = await page.locator("#reader-next").evaluate((el) => {
      (el as HTMLElement).blur();
      return getComputedStyle(el, "::after").display;
    });
    expect(blurred).toBe("none");
  }
  done();
  await context.close();
});

test("keys j, k, s, m, o and ? work on the open article, not while typing or with a dialog or popover open", async ({ browser }, testInfo) => {
  test.skip(!scripted(testInfo), "keyboard shortcuts need JavaScript");
  const { context, page } = await openFresh(browser, testInfo, "keys");
  await context.route("https://fieldnotes.example/**", (route) => route.fulfill({ body: "the original" }));
  const done = watchErrors(page);
  await openFirst(page, "all");

  await page.keyboard.press("j");
  await expect(heading(page, SECOND)).toBeVisible();
  await page.keyboard.press("k");
  await expect(heading(page, FIRST)).toBeVisible();

  const star = page.getByRole("button", { name: "Star" });
  await page.keyboard.press("s");
  await expect(star).toHaveAttribute("aria-pressed", "true");
  await page.keyboard.press("s");
  await expect(star).toHaveAttribute("aria-pressed", "false");

  const popup = page.waitForEvent("popup");
  await page.keyboard.press("o");
  const original = await popup;
  expect(original.url()).toBe("https://fieldnotes.example/quiet-rewards");
  await original.close();
  await page.bringToFront();

  // From here an article in the middle is open: both neighbour links exist, so every key could act.
  await page.keyboard.press("j");
  await expect(heading(page, SECOND)).toBeVisible();
  await expect(page.locator("#reader-prev")).toBeAttached();
  await expect(page.locator("#reader-next")).toBeAttached();
  const url = page.url();
  const KEYS = ["j", "k", "s", "m", "o", "?"];
  const unchanged = async () => {
    await page.waitForTimeout(250); // a key that acted would have started a visit or a request by now
    expect(page.url()).toBe(url);
    await expect(heading(page, SECOND)).toBeVisible();
    await expect(star).toHaveAttribute("aria-pressed", "false");
    expect(context.pages()).toHaveLength(1); // no original opened
  };

  // Typing in a field: the letters are text.
  await page.evaluate(() => {
    const field = document.createElement("input");
    field.id = "spec-typing";
    document.querySelector(".app-reader-toolbar")!.append(field);
  });
  await page.locator("#spec-typing").focus();
  for (const key of KEYS) await page.keyboard.press(key);
  await expect(page.locator("#spec-typing")).toHaveValue("jksmo?");
  await unchanged();
  await page.locator("#spec-typing").evaluate((field) => field.remove());

  // ? opens the help and moves the focus into it; there no key acts; Escape closes it and the focus
  // returns to where it was.
  await star.focus();
  await page.keyboard.press("?");
  const help = page.getByRole("dialog", { name: "Keyboard shortcuts" });
  await expect(help).toBeVisible();
  await expect(help.getByRole("button", { name: "Close" })).toBeFocused();
  for (const key of KEYS) await page.keyboard.press(key);
  await expect(help).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(help).toBeHidden();
  await expect(star).toBeFocused();
  await unchanged();

  // An open popover (mark all read in the list header; the list is hidden on phones) takes the keys too.
  if (!phone(testInfo)) {
    await page.locator(".app-list-actions").getByRole("button", { name: "Mark all read" }).click();
    await expect(page.locator("#mark-read-confirm")).toBeVisible();
    for (const key of KEYS) await page.keyboard.press(key);
    await expect(page.locator("#mark-read-confirm")).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(page.locator("#mark-read-confirm")).toBeHidden();
    await unchanged();
  }

  await page.keyboard.press("m");
  await expect(page).toHaveURL(/\/all$/);
  await expect(card(page, SECOND).locator(".unread-dot")).toHaveCount(1);
  done();
  await context.close();
});

test("with the shortcuts turned off in Settings no key acts, and the tooltips name no key", async ({ browser }, testInfo) => {
  test.skip(!scripted(testInfo), "keyboard shortcuts need JavaScript");
  const { context, page } = await openFresh(browser, testInfo, "keys-off");
  const done = watchErrors(page);
  await page.goto("/settings");
  const section = page.locator("section", { has: page.getByRole("heading", { name: "Keyboard shortcuts" }) });
  await expect(section.locator(".app-keys")).toContainText("Next article");
  await section.getByLabel("Use single-key shortcuts").uncheck();
  await section.getByRole("button", { name: "Save" }).click();
  await expect(section.getByLabel("Use single-key shortcuts")).not.toBeChecked();
  await openFirst(page, "all");

  for (const key of ["j", "s", "?"]) await page.keyboard.press(key);
  await page.waitForTimeout(250);
  await expect(heading(page, FIRST)).toBeVisible();
  await expect(page.locator("#reader-star")).toHaveAttribute("aria-pressed", "false");
  await expect(page.locator("#keyboard-help")).toHaveCount(0);
  const tooltip = await page.locator("#reader-star").evaluate((el) => getComputedStyle(el, "::after").content);
  expect(tooltip).toBe('"Star"');
  done();
  await context.close();
});

test("the focus follows the reader: into the article on the phone, back to its card, to the list heading after a page visit", async ({ browser }, testInfo) => {
  test.skip(!scripted(testInfo), "Turbo updates; without JavaScript every step is a page load");
  const { context, page } = await openFresh(browser, testInfo, "focus-moves");
  const done = watchErrors(page);
  await addFixtureFeed(page, "/feeds/shell.xml");
  await page.goto("/unread");
  await card(page, FIRST).focus();
  let visit = recorded(page);
  await page.keyboard.press("Enter");
  await expect(heading(page, FIRST)).toBeVisible();
  await visit;
  if (phone(testInfo)) {
    // The list is out of sight now: the focus moves to the article's heading.
    await expect(page.locator("#reader-title")).toBeFocused();
    // Back to the list: the focus returns to the card of the article.
    await page.getByRole("link", { name: "Back to the list" }).focus();
    await page.keyboard.press("Enter");
    await expect(page.locator(".app-list")).toBeVisible();
    await expect(card(page, FIRST)).toBeFocused();
    visit = recorded(page);
    await page.keyboard.press("Enter");
    await expect(page.locator("#reader-title")).toBeFocused();
    await visit;
  } else {
    await expect(card(page, FIRST)).toBeFocused(); // beside the list, the focus stays in it
  }

  // Mark unread is a page visit to the list: the focus goes to its heading.
  await page.locator("#reader-read").focus();
  await page.keyboard.press("Enter");
  await expect(page).toHaveURL(/\/unread$/);
  await expect(page.locator("#list-title")).toBeFocused();
  // So does Mark all read.
  await page.locator(".app-list-actions").getByRole("button", { name: "Mark all read" }).click();
  await page.locator("#mark-read-confirm").getByRole("button", { name: "Mark all read" }).click();
  await expect(heading(page, "Unread")).toBeVisible();
  await expect(page.locator("#list-title")).toBeFocused();
  done();
  await context.close();
});

test("after a dialog's form succeeds, the focus is on the new page's heading", async ({ browser }, testInfo) => {
  test.skip(!scripted(testInfo), "without JavaScript the dialog is a page");
  const { context, page } = await openFresh(browser, testInfo, "dialog-focus");
  const done = watchErrors(page);
  await page.goto("/unread");
  if (width(testInfo) < 1200) await openDrawer(page);
  await page.locator("#sidebar").getByRole("link", { name: "New folder" }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("Name").fill("Reading");
  await dialog.getByRole("button", { name: "Create folder" }).click();
  await expect(heading(page, "Reading")).toBeVisible();
  await expect(page.locator("#list-title")).toBeFocused();
  await page.keyboard.press("Tab"); // and Tab goes on from there, into the list header
  await expect(page.locator(".app-list-actions a").first()).toBeFocused();
  done();
  await context.close();
});

test("the list keeps its scroll position while an article is open", async ({ browser }, testInfo) => {
  test.skip(!scripted(testInfo), "without JavaScript opening an article loads a new page");
  const { context, page } = await openFresh(browser, testInfo, "scroll");
  const done = watchErrors(page);
  const id = await addFixtureFeed(page, "/feeds/many.xml");
  await page.goto(`/feeds/${id}?show=all`);
  const list = page.locator(".app-list-scroll");
  await list.evaluate((el) => (el.scrollTop = 600));
  const top = await list.evaluate((el) => el.scrollTop);
  expect(top).toBeGreaterThan(300);

  const target = page.locator(".article-preview").nth(8);
  const title = (await target.locator(".article-preview-title").textContent())!;
  await target.click();
  await expect(heading(page, title)).toBeVisible();
  if (phone(testInfo)) {
    await expect(page.locator(".app-list")).toBeHidden();
    await page.getByRole("link", { name: "Back to the list" }).click();
    await expect(page).toHaveURL(new RegExp(`/feeds/${id}\\?show=all$`));
    await expect(page.locator(".app-list")).toBeVisible();
    await expect(page.locator(".app-app")).toHaveAttribute("data-mobile-view", "list");
  }
  expect(await list.evaluate((el) => el.scrollTop)).toBe(top);
  done();
  await context.close();
});

test("a collapsed folder stays collapsed after opening an article and after a reload", async ({ browser }, testInfo) => {
  const { context, page } = await openFresh(browser, testInfo, "folder");
  const done = watchErrors(page);
  const feed = await addFixtureFeed(page, "/feeds/shell.xml");
  const folder = await addFolder(page, "Reading");
  await submitForm(page, `/feeds/${feed}/edit`, `/feeds/${feed}/edit`, { title: "", folder_id: folder });
  const drawer = width(testInfo) < 1200;
  const sidebar = page.locator("#sidebar");
  const toggle = sidebar.getByRole("button", { name: "Feeds in Reading" });
  const feedLink = sidebar.getByRole("link", { name: /^Field Notes/ });

  await page.goto("/unread");
  const unread = Number(await count(page, "unread").textContent());
  if (drawer) await openDrawer(page);
  await expect(toggle).toHaveAttribute("aria-expanded", "true");
  await expect(feedLink).toBeVisible();
  await toggle.click();
  if (!scripted(testInfo) && drawer) await openDrawer(page); // a new page, the drawer closed
  await expect(toggle).toHaveAttribute("aria-expanded", "false");
  await expect(feedLink).toBeHidden();
  if (scripted(testInfo)) await expect(toggle).toBeFocused(); // only the sidebar frame changed

  // Opening an article reloads the sidebar (with JavaScript) or the page: still collapsed.
  if (drawer) await page.keyboard.press("Escape");
  await card(page, FIRST).click();
  await expect(heading(page, FIRST)).toBeVisible();
  await expect(count(page, "unread")).toHaveText(String(unread - 1)); // the sidebar was rendered again
  // On a phone the reader covers the list and its "Show feeds" button.
  if (phone(testInfo)) await page.getByRole("link", { name: "Back to the list" }).click();
  if (drawer) await openDrawer(page);
  await expect(toggle).toHaveAttribute("aria-expanded", "false");
  await page.reload();
  if (drawer) await openDrawer(page);
  await expect(toggle).toHaveAttribute("aria-expanded", "false");
  await expect(feedLink).toBeHidden();

  await toggle.click();
  if (!scripted(testInfo) && drawer) await openDrawer(page);
  await expect(toggle).toHaveAttribute("aria-expanded", "true");
  await expect(feedLink).toBeVisible();
  done();
  await context.close();
});

// Turbo 8.0.23 reads a frame visit's answer once more after rendering it, to record the history
// entry; a visit that starts in between cancels that read (docs/upstream/turbo-frame-advance-abort.md).
// Clicking the previous link while Turbo announces the next article's render hits that window every time.
test("going on in the reader before Turbo has finished the last visit logs no error", async ({ browser }, testInfo) => {
  test.skip(!scripted(testInfo), "a Turbo frame visit");
  const { context, page } = await openFresh(browser, testInfo, "quick-next");
  const done = watchErrors(page);
  await openFirst(page, "all");
  const first = new URL(page.url()).pathname;
  await page.evaluate(() => {
    const reader = document.getElementById("article_reader")!;
    const loads: string[] = ((window as unknown as { specLoads: string[] }).specLoads = []);
    reader.addEventListener("turbo:frame-load", () => loads.push(reader.querySelector("#reader-title")!.textContent!));
    reader.addEventListener("turbo:frame-render", () => reader.querySelector<HTMLElement>("a[rel=prev]")?.click(), { once: true });
  });
  await page.keyboard.press("j"); // clicks the next link, which only the phone shows
  // Both visits ran, in order: the next article, then straight back.
  await expect.poll(() => page.evaluate(() => (window as unknown as { specLoads: string[] }).specLoads)).toEqual([SECOND, FIRST]);
  await expect(page).toHaveURL((url) => url.pathname === first);
  await expect(heading(page, FIRST)).toBeVisible();
  await page.evaluate(() => new Promise((resolve) => setTimeout(resolve, 0))); // the cancelled read rejects in a later task
  done();
  await context.close();
});

test("an AbortError that is not Turbo's cancelled reader visit is still reported", async ({ browser }, testInfo) => {
  test.skip(!scripted(testInfo), "a script error");
  const { context, page } = await openFresh(browser, testInfo, "other-abort");
  await page.goto("/unread");
  const errors: string[] = [];
  page.on("pageerror", (error) => errors.push(error.message));
  await page.evaluate(() => {
    void Promise.reject(new DOMException("an unrelated request was aborted", "AbortError"));
  });
  await expect.poll(() => errors.join("\n")).toContain("an unrelated request was aborted");
  await context.close();
});
