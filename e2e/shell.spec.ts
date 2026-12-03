import { expect, test, type Page, type TestInfo } from "@playwright/test";
import { checkA11y } from "./support/a11y";
import { openAs, openDrawer, openFresh, openWith, watchErrors } from "./support/contexts";
import { FIXTURES, addFixtureFeed, addFolder } from "./support/feeds";
import { shot } from "./support/screenshots";
import { themeFor } from "./support/users";

// The reading shell (ADR-0002, ADR-0003, ADR-0013) in every project. Tests that open entries use
// fresh accounts: opening marks read, and the shared theme users must stay as they are.

const DARK_CANVAS = "rgb(16, 27, 22)";
const LIGHT_CANVAS = "rgb(247, 246, 241)";
const FIRST = "The quiet rewards of getting outside"; // the newest item of spec/fixtures/feeds/shell.xml

const width = (testInfo: TestInfo) => testInfo.project.use.viewport!.width;
const phone = (testInfo: TestInfo) => width(testInfo) < 768;
const unreadCount = (page: Page) => page.locator('#sidebar a.nav-link[href="/unread"] .nav-count');
const scripted = (testInfo: TestInfo) => testInfo.project.use.javaScriptEnabled !== false;
const popoverOpen = (page: Page) => page.locator("#sidebar-drawer").evaluate((drawer) => drawer.matches(":popover-open"));

test("three columns from 1200 px, two from 768 px, one below", async ({ browser }, testInfo) => {
  const { context, page } = await openAs(browser, testInfo, "theme");
  await page.goto("/unread");
  const sizes: [number, number][] = [[1440, 3], [1200, 3], [1199, 2], [768, 2], [767, 1], [390, 1]];
  const panes = async () => {
    const boxes = [];
    for (const pane of [".app-sidebar", ".app-list", ".app-reader"]) {
      const locator = page.locator(pane);
      if (await locator.isVisible()) boxes.push((await locator.boundingBox())!);
    }
    return boxes;
  };
  for (const [w, columns] of sizes) {
    await page.setViewportSize({ width: w, height: 800 });
    // Polled: below 1200 px the sidebar slides out rather than vanishing.
    await expect.poll(async () => (await panes()).length, { message: `${w} px` }).toBe(columns);
    // Columns side by side, not stacked: one after the other from the left edge to the right, each as tall as the shell.
    const boxes = await panes();
    let left = 0;
    for (const box of boxes) {
      expect(Math.round(box.x), `${w} px`).toBe(left);
      expect(box.y, `${w} px`).toBe(boxes[0].y);
      expect(box.height, `${w} px`).toBeGreaterThan(500);
      left = Math.round(box.x + box.width);
    }
    expect(left, `${w} px`).toBe(w);
  }
  await context.close();
});

test("below 1200 px the sidebar is a popover that closes on navigation", async ({ browser }, testInfo) => {
  test.skip(width(testInfo) >= 1200, "the sidebar is a permanent column");
  const { context, page } = await openAs(browser, testInfo, "theme");
  const done = watchErrors(page);
  await page.goto("/unread");
  const sidebar = page.locator("#sidebar-drawer");
  await expect(sidebar).toBeHidden();

  expect(await popoverOpen(page)).toBe(false);
  await openDrawer(page);
  await expect(sidebar).toBeVisible();
  expect(await popoverOpen(page)).toBe(true); // the platform's popover, not a scripted overlay
  await checkA11y(page, testInfo);
  await shot(page, testInfo, "drawer-open");
  await sidebar.getByRole("link", { name: "Starred" }).click();
  await expect(page).toHaveURL(/\/starred$/);
  await expect(page.getByRole("heading", { level: 1, name: "Starred" })).toBeVisible();
  await expect(sidebar).toBeHidden();
  expect(await popoverOpen(page)).toBe(false);

  await openDrawer(page);
  await sidebar.getByRole("button", { name: "Close the sidebar" }).click();
  await expect(sidebar).toBeHidden();
  expect(await popoverOpen(page)).toBe(false);

  // The phone's bottom navigation only goes places; the sidebar opens from the list header.
  const bottomNav = page.locator(".app-mobile-nav");
  if (phone(testInfo)) {
    await expect(bottomNav).toBeVisible();
    await expect(bottomNav.getByRole("button")).toHaveCount(0);
    await expect(bottomNav.getByRole("link")).toHaveText(["Unread", "Starred", "Today", "All articles"]);
    await expect(bottomNav.getByRole("link", { name: "Starred" })).toHaveAttribute("aria-current", "page");
    await bottomNav.getByRole("link", { name: "Today" }).click();
    await expect(page.getByRole("heading", { level: 1, name: "Today" })).toBeVisible();
  } else {
    await expect(bottomNav).toBeHidden();
  }
  done();
  await context.close();
});

test("opening a card: entry URL, reader, current and read card, lower count; Back, reload, deep link", async ({
  browser,
}, testInfo) => {
  const { context, page } = await openFresh(browser, testInfo, "open");
  const done = watchErrors(page);
  await addFixtureFeed(page, "/feeds/shell.xml");
  await page.goto("/unread", { waitUntil: "networkidle" });
  const before = Number(await unreadCount(page).textContent());
  expect(before).toBeGreaterThan(2);
  await checkA11y(page, testInfo);
  await shot(page, testInfo, "unread");

  const card = page.locator(".article-preview", { hasText: FIRST });
  await expect(card.locator(".unread-dot")).toHaveCount(1);
  // With JavaScript the reader frame loads the entry (ADR-0003) and the page around it stays.
  const frameRequest = scripted(testInfo)
    ? page.waitForRequest((r) => /\/unread\/entries\/\d+$/.test(r.url()) && r.headers()["turbo-frame"] === "article_reader")
    : null;
  if (scripted(testInfo)) await page.evaluate(() => document.documentElement.setAttribute("data-spec-shell", "kept"));
  await card.click();
  await expect(page).toHaveURL(/\/unread\/entries\/\d+$/);
  await frameRequest;
  const entryPath = new URL(page.url()).pathname;

  const expectOpen = async (p: Page, unread: number) => {
    const open = p.locator(".article-preview", { hasText: FIRST });
    await expect(p.getByRole("heading", { level: 1, name: FIRST })).toBeVisible();
    await expect(open).toHaveAttribute("aria-current", "true");
    await expect(open).toHaveClass(/is-read/);
    await expect(open.locator(".unread-dot")).toHaveCount(0);
    await expect(open.locator(".article-preview-title")).toHaveCSS("font-weight", "500"); // dimmed
    await expect(unreadCount(p)).toHaveText(String(unread));
    await expect(p.locator(".app-app")).toHaveAttribute("data-mobile-view", "reader");
    if (phone(testInfo)) {
      await expect(p.locator(".app-list")).toBeHidden();
      await expect(p.locator(".app-mobile-nav")).toBeHidden();
    }
  };
  await expectOpen(page, before - 1);
  if (scripted(testInfo)) await expect(page.locator("html")).toHaveAttribute("data-spec-shell", "kept");
  await expect(page.locator(".article-preview:not(.is-read) .article-preview-title").first()).toHaveCSS("font-weight", "680");
  await page.waitForLoadState("networkidle");
  await checkA11y(page, testInfo);
  await shot(page, testInfo, "entry");

  // The next article, then Back twice without a reload: each page shows the server's state again,
  // not a snapshot from before the articles were read. The phone has the reader's Next link; wider
  // screens have the list beside the reader (the link is shown on the phone only).
  if (phone(testInfo)) await page.getByRole("link", { name: "Next article" }).click();
  else await page.locator(".article-preview").nth(1).click();
  await expect(page).toHaveURL((url) => /\/unread\/entries\/\d+$/.test(url.pathname) && url.pathname !== entryPath);
  await expect(unreadCount(page)).toHaveText(String(before - 2));
  await page.goBack();
  await expect(page).toHaveURL((url) => url.pathname === entryPath);
  await expectOpen(page, before - 2);
  await page.goBack();
  await expect(page).toHaveURL(/\/unread$/);
  await expect(page.getByRole("heading", { level: 1, name: "Unread" })).toBeVisible();
  await expect(page.locator(".app-app")).toHaveAttribute("data-mobile-view", "list");
  await expect(unreadCount(page)).toHaveText(String(before - 2));
  await expect(page.locator(".article-preview", { hasText: FIRST })).toHaveCount(0);

  // Reload, and a deep link in another browser of the same user, show the same state.
  await page.goForward();
  await expectOpen(page, before - 2);
  await page.reload();
  await expectOpen(page, before - 2);
  const second = await openWith(browser, testInfo, await context.storageState());
  await second.page.goto(entryPath);
  await expectOpen(second.page, before - 2);
  await second.context.close();

  // Mark unread ends on the list; Back opens the article again, which marks it read again (ADR-0003).
  await page.getByRole("button", { name: "Mark unread" }).click();
  await expect(page).toHaveURL(/\/unread$/);
  await expect(unreadCount(page)).toHaveText(String(before - 1));
  await page.goBack();
  await expect(page).toHaveURL((url) => url.pathname === entryPath);
  await expectOpen(page, before - 2);

  if (phone(testInfo)) {
    await page.getByRole("link", { name: "Back to the list" }).click();
    await expect(page).toHaveURL(/\/unread$/);
    await expect(page.locator(".app-list")).toBeVisible();
    await expect(page.locator(".app-mobile-nav")).toBeVisible();
  }
  done();
  await context.close();
});

test("empty states: no feeds, nothing starred, all read", async ({ browser }, testInfo) => {
  const { context, page } = await openFresh(browser, testInfo, "empty");
  const done = watchErrors(page);
  const empty = page.locator(".empty-state");

  await page.goto("/unread", { waitUntil: "networkidle" });
  await expect(empty.getByRole("heading", { name: "No feeds yet" })).toBeVisible();
  await expect(empty.locator("img")).toHaveAttribute("src", /empty-feeds/);
  await expect(empty.getByRole("link", { name: "Add a feed" })).toBeVisible();
  await checkA11y(page, testInfo);
  await shot(page, testInfo, "no-feeds");

  await page.goto("/starred", { waitUntil: "networkidle" });
  await expect(empty.getByRole("heading", { name: "Nothing starred yet" })).toBeVisible();
  await expect(empty.locator("img")).toHaveAttribute("src", /empty-saved/);
  await checkA11y(page, testInfo);
  await shot(page, testInfo, "starred-empty");

  // A plain GET of an entry URL marks it read (ADR-0003): open every unread entry.
  await addFixtureFeed(page, "/feeds/shell.xml");
  await page.goto("/unread");
  const hrefs = await Promise.all((await page.locator(".article-preview").all()).map((card) => card.getAttribute("href")));
  expect(hrefs.length).toBeGreaterThan(0);
  for (const href of hrefs) expect((await page.request.get(href!)).status()).toBe(200);

  await page.goto("/unread", { waitUntil: "networkidle" });
  await expect(empty.getByRole("heading", { name: "All caught up" })).toBeVisible();
  await expect(empty.locator("img")).toHaveAttribute("src", /empty-inbox/);
  await checkA11y(page, testInfo);
  await shot(page, testInfo, "unread-empty");
  done();
  await context.close();
});

test("the theme is in the HTML response, and the sidebar loads only the matching landscape", async ({ browser }, testInfo) => {
  const { context, page } = await openAs(browser, testInfo, "theme");
  const theme = themeFor(testInfo);
  const requested: string[] = [];
  page.on("request", (request) => requested.push(request.url()));

  const response = await page.goto("/unread", { waitUntil: "networkidle" });
  const html = await response!.text();
  if (theme === "system") {
    expect(html).not.toMatch(/<html[^>]*data-theme/);
  } else {
    expect(html).toMatch(new RegExp(`<html[^>]*data-theme="${theme}"`));
  }
  const dark = theme === "dark" || (theme === "system" && testInfo.project.use.colorScheme === "dark");
  await expect(page.locator("body")).toHaveCSS("background-color", dark ? DARK_CANVAS : LIGHT_CANVAS);

  const shown = dark ? "dark" : "light";
  const other = dark ? "light" : "dark";
  // One <picture>: the dark source's media follows the theme, the browser fetches only what it shows.
  const art = page.locator(".sidebar-illustration");
  await expect(art).toHaveCount(1);
  await expect(art).toHaveAttribute("loading", "lazy");
  // Below 1200 px the artwork is in the closed drawer: it loads when the drawer opens.
  if (width(testInfo) < 1200) await openDrawer(page);
  await expect(art).toBeVisible();
  await expect.poll(() => art.evaluate((img: HTMLImageElement) => img.currentSrc)).toMatch(new RegExp(`sidebar-landscape-${shown}`));
  await expect.poll(() => requested.some((url) => url.includes(`landscape-${shown}`))).toBe(true);
  await page.waitForLoadState("networkidle");
  expect(requested.filter((url) => url.includes(`landscape-${other}`))).toEqual([]);
  await context.close();
});

test("add feed, new folder and OPML import open in a dialog; settings keep the sidebar", async ({ browser }, testInfo) => {
  test.skip(testInfo.project.use.javaScriptEnabled === false, "without JavaScript the links open the pages");
  const { context, page } = await openFresh(browser, testInfo, "modal");
  const done = watchErrors(page);
  await page.goto("/unread");
  const sidebar = page.locator("#sidebar-drawer");
  const dialog = page.getByRole("dialog");
  const openSidebar = async () => {
    if (width(testInfo) < 1200) await openDrawer(page);
  };

  // Add a feed: the form opens in a dialog with the focus in its field; success opens the feed.
  await openSidebar();
  await sidebar.getByRole("link", { name: "Add a feed" }).click();
  await expect(dialog.getByRole("heading", { name: "Add a feed" })).toBeVisible();
  await expect(dialog.getByLabel("Website or feed address")).toBeFocused();
  await checkA11y(page, testInfo);
  await shot(page, testInfo, "modal-feed-new");
  await dialog.getByLabel("Website or feed address").fill(`${FIXTURES}/feeds/shell.xml`);
  await dialog.getByRole("button", { name: "Add feed" }).click();
  await expect(page).toHaveURL(/\/feeds\/\d+$/);
  await expect(page.getByRole("heading", { level: 1, name: "Field Notes" })).toBeVisible();
  await expect(dialog).toHaveCount(0);

  // New folder: Escape closes the dialog; a second try creates the folder.
  await openSidebar();
  await sidebar.getByRole("link", { name: "New folder" }).click();
  await expect(dialog.getByRole("heading", { name: "New folder" })).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(dialog).toHaveCount(0);
  await openSidebar();
  await sidebar.getByRole("link", { name: "New folder" }).click();
  await dialog.getByLabel("Name").fill("Reading");
  await dialog.getByRole("button", { name: "Create folder" }).click();
  await expect(page).toHaveURL(/\/folders\/\d+$/);
  await expect(page.getByRole("heading", { level: 1, name: "Reading" })).toBeVisible();
  // The folder's open/close toggle is a full target of the design system (40 × 40 px).
  await openSidebar();
  const toggle = (await sidebar.locator(".app-folder-toggle button").first().boundingBox())!;
  expect(Math.min(toggle.width, toggle.height)).toBeGreaterThanOrEqual(40);
  if (width(testInfo) < 1200) await page.keyboard.press("Escape");

  // OPML import: choosing (or dropping) a file imports it at once, the report stays in the dialog.
  await openSidebar();
  await sidebar.getByRole("link", { name: "Import OPML" }).click();
  await expect(dialog.getByRole("heading", { name: "Import OPML" })).toBeVisible();
  await expect(dialog.getByRole("button", { name: "Import" })).toBeHidden();
  await shot(page, testInfo, "modal-opml");
  const opml = `<?xml version="1.0"?><opml version="2.0"><head><title>t</title></head><body>
    <outline text="Field Notes again" type="rss" xmlUrl="${FIXTURES}/feeds/shell.xml?copy=1"/></body></opml>`;
  await dialog.getByLabel(/Drop an OPML file/).setInputFiles({ name: "feeds.opml", mimeType: "text/x-opml", buffer: Buffer.from(opml) });
  await expect(dialog.getByText("Imported feeds: 1")).toBeVisible();
  await dialog.getByRole("link", { name: "Go to your articles" }).click();
  await expect(page).toHaveURL(/\/unread$/);
  await expect(dialog).toHaveCount(0);

  // Settings are a page in the shell: the sidebar is there (a drawer below 1200 px).
  await openSidebar();
  await sidebar.getByRole("link", { name: "Settings" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Settings" })).toBeVisible();
  if (width(testInfo) >= 1200) {
    await expect(sidebar.getByRole("link", { name: "Settings" })).toHaveAttribute("aria-current", "page");
  } else {
    await openSidebar();
    await expect(sidebar.getByRole("link", { name: "Settings" })).toHaveAttribute("aria-current", "page");
  }
  done();
  await context.close();
});

test("feed and folder settings, unsubscribe and delete folder open in their own dialogs", async ({ browser }, testInfo) => {
  test.skip(!scripted(testInfo), "without JavaScript the links open the pages");
  const { context, page } = await openFresh(browser, testInfo, "settings-modal");
  const done = watchErrors(page);
  const feedId = await addFixtureFeed(page, "/feeds/shell.xml");
  const folderId = await addFolder(page, "Reading");
  const dialog = page.getByRole("dialog");
  const actions = page.locator(".app-list-actions");
  const sidebarHas = async (name: string) => {
    if (width(testInfo) < 1200) await openDrawer(page);
    const visible = await page.locator("#sidebar").getByRole("link", { name: new RegExp(`^${name}`) }).isVisible();
    if (width(testInfo) < 1200) await page.keyboard.press("Escape");
    return visible;
  };

  // Folder settings: renaming ends the dialog on the list, which shows the new name.
  await page.goto(`/folders/${folderId}`);
  await actions.getByRole("link", { name: "Folder settings" }).click();
  await expect(dialog.getByRole("heading", { name: "Folder", exact: true })).toBeVisible();
  await expect(page).toHaveURL(new RegExp(`/folders/${folderId}$`));
  await checkA11y(page, testInfo);
  await shot(page, testInfo, "modal-folder-edit");
  await dialog.getByLabel("Name", { exact: true }).fill("Morning");
  await dialog.getByRole("button", { name: "Save" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Morning" })).toBeVisible();
  await expect(page).toHaveURL(new RegExp(`/folders/${folderId}$`));
  await expect(dialog).toHaveCount(0);
  expect(await sidebarHas("Morning")).toBe(true);

  // Delete folder: Cancel and Escape keep it; confirming deletes it and opens Unread.
  await actions.getByRole("link", { name: "Delete folder" }).click();
  await expect(dialog.getByRole("heading", { name: "Delete folder" })).toBeVisible();
  await checkA11y(page, testInfo);
  await shot(page, testInfo, "modal-folder-delete");
  await dialog.getByRole("button", { name: "Cancel" }).click();
  await expect(dialog).toHaveCount(0);
  await actions.getByRole("link", { name: "Delete folder" }).click();
  await expect(dialog.getByRole("heading", { name: "Delete folder" })).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(dialog).toHaveCount(0);
  await expect(page.getByRole("heading", { level: 1, name: "Morning" })).toBeVisible();
  await actions.getByRole("link", { name: "Delete folder" }).click();
  await dialog.getByRole("button", { name: "Yes, delete" }).click();
  await expect(page).toHaveURL(/\/unread$/);
  await expect(dialog).toHaveCount(0);
  expect(await sidebarHas("Morning")).toBe(false);

  // Feed settings: "Fetch now" answers in the dialog; saving ends it on the feed's list.
  await page.goto(`/feeds/${feedId}`);
  await actions.getByRole("link", { name: "Feed settings" }).click();
  await expect(dialog.getByRole("heading", { name: "Feed settings" })).toBeVisible();
  await checkA11y(page, testInfo);
  await shot(page, testInfo, "modal-feed-edit");
  await dialog.getByRole("button", { name: "Fetch now" }).click();
  await expect(dialog.getByText("The feed is due now.")).toBeVisible();
  await expect(page).toHaveURL(new RegExp(`/feeds/${feedId}$`));
  await dialog.getByLabel("Name", { exact: true }).fill("My notes");
  await dialog.getByRole("button", { name: "Save" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "My notes" })).toBeVisible();
  await expect(page).toHaveURL(new RegExp(`/feeds/${feedId}$`));
  await expect(dialog).toHaveCount(0);

  // Unsubscribe: its own dialog; confirming leaves the feed and opens Unread.
  await actions.getByRole("link", { name: "Unsubscribe" }).click();
  await expect(dialog.getByRole("heading", { name: "Unsubscribe" })).toBeVisible();
  await checkA11y(page, testInfo);
  await shot(page, testInfo, "modal-feed-unsubscribe");
  await dialog.getByRole("button", { name: "Yes, unsubscribe" }).click();
  await expect(page).toHaveURL(/\/unread$/);
  await expect(page.getByRole("heading", { name: "No feeds yet" })).toBeVisible();
  done();
  await context.close();
});

test("the sidebar's theme switch applies with one click", async ({ browser }, testInfo) => {
  const { context, page } = await openFresh(browser, testInfo, "theme-click");
  const done = watchErrors(page);
  await page.goto("/unread", { waitUntil: "networkidle" });
  const drawer = width(testInfo) < 1200;
  if (drawer) await openDrawer(page);
  const themes = page.locator("#sidebar").getByRole("group", { name: "Theme" });
  const html = page.locator("html");
  const art = page.locator(".sidebar-illustration");
  const metas = page.locator('meta[name="theme-color"]');
  if (!scripted(testInfo)) {
    // Without JavaScript the form posts and the page comes back with the new theme.
    await themes.getByRole("button", { name: "Dark" }).click();
    await expect(page).toHaveURL(/\/unread$/);
    await expect(html).toHaveAttribute("data-theme", "dark");
    if (drawer) await openDrawer(page);
    await expect(themes.getByRole("button", { name: "Dark" })).toHaveAttribute("aria-pressed", "true");
    done();
    await context.close();
    return;
  }

  // With JavaScript the choice is saved in the background: no page load, the drawer stays open,
  // the focus stays on the button, and everything that depends on the theme follows.
  await page.evaluate(() => document.documentElement.setAttribute("data-spec-shell", "kept"));
  const saved = page.waitForResponse((r) => r.url().endsWith("/settings/theme") && r.request().method() === "POST");
  await themes.getByRole("button", { name: "Dark" }).click();
  expect((await saved).status()).toBe(204); // saved: not a redirect, which would be sign-in
  await expect(html).toHaveAttribute("data-theme", "dark");
  await expect(html).toHaveAttribute("data-spec-shell", "kept");
  await expect(page).toHaveURL(/\/unread$/);
  if (drawer) expect(await popoverOpen(page)).toBe(true);
  await expect(themes.getByRole("button", { name: "Dark" })).toBeFocused();
  await expect(themes.getByRole("button", { name: "Dark" })).toHaveAttribute("aria-pressed", "true");
  await expect(themes.getByRole("button", { name: "System" })).toHaveAttribute("aria-pressed", "false");
  await expect(page.locator("body")).toHaveCSS("background-color", DARK_CANVAS);
  await expect(metas).toHaveCount(1);
  await expect(metas).toHaveAttribute("content", "#101B16");
  await expect(page.locator('meta[name="hedgerow-theme"]')).toHaveAttribute("content", "dark");
  await expect.poll(() => art.evaluate((img: HTMLImageElement) => img.currentSrc)).toMatch(/sidebar-landscape-dark/);

  await themes.getByRole("button", { name: "Light" }).click();
  await expect(html).toHaveAttribute("data-theme", "light");
  await expect(metas).toHaveAttribute("content", "#F7F6F1");
  await expect.poll(() => art.evaluate((img: HTMLImageElement) => img.currentSrc)).toMatch(/sidebar-landscape-light/);
  await themes.getByRole("button", { name: "System" }).click();
  await expect(html).not.toHaveAttribute("data-theme", /./);
  await expect(metas).toHaveCount(2);
  await themes.getByRole("button", { name: "Dark" }).click();
  await expect(html).toHaveAttribute("data-theme", "dark");
  if (drawer) expect(await popoverOpen(page)).toBe(true);

  // The next visit is a Turbo visit, not a full load over a stale tracked theme; the server has the choice.
  await page.locator("#sidebar").getByRole("link", { name: "Starred" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Starred" })).toBeVisible();
  await expect(html).toHaveAttribute("data-spec-shell", "kept");
  await page.reload();
  await expect(html).toHaveAttribute("data-theme", "dark");
  await expect(metas).toHaveAttribute("content", "#101B16");
  done();
  await context.close();
});

test("the sidebar's theme switch saves one choice at a time, and the last one wins", async ({ browser }, testInfo) => {
  test.skip(!scripted(testInfo), "without JavaScript each click is a page load");
  const { context, page } = await openFresh(browser, testInfo, "theme-race");
  const done = watchErrors(page);
  await page.goto("/unread", { waitUntil: "networkidle" });
  if (width(testInfo) < 1200) await openDrawer(page);
  const themes = page.locator("#sidebar").getByRole("group", { name: "Theme" });
  // Dark is written at once but answered a second late; Light is not written before Dark. Sent side
  // by side, Light would be saved last and Dark's late answer applied last.
  let darkWritten: Promise<unknown> = Promise.resolve();
  let answered = 0;
  await page.route("**/settings/theme", async (route) => {
    const dark = /name="theme"\r\n\r\ndark/.test(route.request().postData() ?? "");
    if (!dark) await darkWritten;
    const fetched = route.fetch({ maxRedirects: 0 });
    if (dark) darkWritten = fetched;
    const response = await fetched;
    if (dark) await new Promise((resolve) => setTimeout(resolve, 1000));
    await route.fulfill({ response });
    answered++;
  });
  await themes.getByRole("button", { name: "Dark" }).click();
  await themes.getByRole("button", { name: "Light" }).click();
  await expect.poll(() => answered).toBe(2);
  const html = page.locator("html");
  await expect(html).toHaveAttribute("data-theme", "light");
  await expect(page.locator('meta[name="hedgerow-theme"]')).toHaveAttribute("content", "light");
  await expect(themes.getByRole("button", { name: "Light" })).toHaveAttribute("aria-pressed", "true");
  await page.unroute("**/settings/theme");
  await page.reload();
  await expect(html).toHaveAttribute("data-theme", "light");
  done();
  await context.close();
});

test("a theme click after the session ended goes to sign-in and applies nothing", async ({ browser }, testInfo) => {
  test.skip(!scripted(testInfo), "without JavaScript the form post goes to sign-in anyway");
  const { context, page } = await openFresh(browser, testInfo, "theme-expired");
  await page.goto("/unread", { waitUntil: "networkidle" });
  if (width(testInfo) < 1200) await openDrawer(page);
  const before = await page.locator("html").getAttribute("data-theme");
  await context.clearCookies({ name: "hedgerow_session" });
  await page.locator("#sidebar").getByRole("group", { name: "Theme" }).getByRole("button", { name: before === "dark" ? "Light" : "Dark" }).click();
  await expect(page).toHaveURL(/\/sign-in$/);
  await expect(page.getByRole("button", { name: "Sign in" })).toBeVisible();
  await context.close();
});

test("below 1200 px a tap beside the open sidebar closes it and does nothing else", async ({ browser }, testInfo) => {
  test.skip(width(testInfo) >= 1200, "the sidebar is a permanent column");
  const { context, page } = await openFresh(browser, testInfo, "scrim");
  const done = watchErrors(page);
  await addFixtureFeed(page, "/feeds/shell.xml");
  await page.goto("/unread", { waitUntil: "networkidle" });
  const card = page.locator(".article-preview", { hasText: FIRST });
  await openDrawer(page);
  const sidebar = (await page.locator("#sidebar-drawer").boundingBox())!;
  const box = (await card.boundingBox())!;
  const x = Math.round(sidebar.x + sidebar.width + 20);
  const y = Math.round(box.y + box.height / 2);
  expect(x).toBeLessThan(box.x + box.width); // the card lies under the tap
  // A click that went through, however late, would ask for the entry (Turbo's fetch or a page load).
  const entryRequests: string[] = [];
  page.on("request", (request) => /\/entries\/\d+/.test(request.url()) && entryRequests.push(request.url()));
  if (scripted(testInfo)) {
    await page.evaluate(() => {
      (window as any).specClicks = [];
      document.addEventListener("click", (event) => (window as any).specClicks.push((event.target as Element).className), true);
    });
  }
  // A named button for a screen reader's pointer, out of the Tab order.
  const scrim = page.locator(".app-sidebar-scrim");
  await expect(scrim).toHaveAttribute("aria-label", "Close the sidebar");
  await expect(scrim).not.toHaveAttribute("aria-hidden", /./);
  await expect(scrim).toHaveAttribute("tabindex", "-1");
  if (testInfo.project.use.hasTouch) await page.touchscreen.tap(x, y);
  else await page.mouse.click(x, y);
  await expect.poll(() => popoverOpen(page)).toBe(false);
  await expect(page.locator("#sidebar-drawer")).toBeHidden();
  // The tap's one click reached the scrim (as an invoker it is what closed the drawer).
  if (scripted(testInfo)) await expect.poll(() => page.evaluate(() => (window as any).specClicks)).toEqual(["app-sidebar-scrim"]);
  // Focus does not stay on the vanished scrim.
  expect(await scrim.evaluate((el) => el === document.activeElement)).toBe(false);
  await expect(page).toHaveURL(/\/unread$/);
  await expect(card).not.toHaveAttribute("aria-current", "true");
  await expect(page.getByRole("heading", { level: 1, name: "Unread" })).toBeVisible();
  expect(entryRequests).toEqual([]);
  // Once closed the list takes taps again.
  await card.click();
  await expect(page).toHaveURL(/\/unread\/entries\/\d+$/);

  // Escape and the close button still close it.
  await page.goto("/unread");
  await openDrawer(page);
  await page.keyboard.press("Escape");
  await expect.poll(() => popoverOpen(page)).toBe(false);
  await openDrawer(page);
  await page.locator("#sidebar-drawer").getByRole("button", { name: "Close the sidebar" }).click();
  await expect.poll(() => popoverOpen(page)).toBe(false);
  await expect(page).toHaveURL(/\/unread$/);
  done();
  await context.close();
});

test("closing the dialog after an OPML import shows the imported feed", async ({ browser }, testInfo) => {
  test.skip(!scripted(testInfo), "without JavaScript the import is a page");
  const { context, page } = await openFresh(browser, testInfo, "opml-close");
  const done = watchErrors(page);
  await page.goto("/unread");
  const noFeeds = page.getByRole("heading", { name: "No feeds yet" });
  await expect(noFeeds).toBeVisible();
  await page.locator(".empty-state").getByRole("link", { name: "Import OPML" }).click();
  const dialog = page.getByRole("dialog");
  const opml = `<?xml version="1.0"?><opml version="2.0"><head><title>t</title></head><body>
    <outline text="Field Notes" type="rss" xmlUrl="${FIXTURES}/feeds/shell.xml"/></body></opml>`;
  await dialog.getByLabel(/Drop an OPML file/).setInputFiles({ name: "feeds.opml", mimeType: "text/x-opml", buffer: Buffer.from(opml) });
  await expect(dialog.getByText("Imported feeds: 1")).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(dialog).toHaveCount(0);
  await expect(page).toHaveURL(/\/unread$/);
  await expect(noFeeds).toHaveCount(0);
  if (width(testInfo) < 1200) await openDrawer(page);
  await expect(page.locator("#sidebar").getByRole("link", { name: /Field Notes/ })).toBeVisible();
  done();
  await context.close();
});

test("a click after the session ended opens the sign-in page", async ({ browser }, testInfo) => {
  test.skip(!scripted(testInfo), "without JavaScript every click is a page visit");
  const { context, page } = await openFresh(browser, testInfo, "expired");
  await addFixtureFeed(page, "/feeds/shell.xml");
  await page.goto("/unread");
  await context.clearCookies();
  await page.locator(".article-preview", { hasText: FIRST }).click();
  await expect(page).toHaveURL(/\/sign-in/);
  await expect(page.getByRole("heading", { level: 1, name: "Sign in to hedgerow" })).toBeVisible();
  await context.close();
});

test("without JavaScript, add feed, new folder, OPML import and the feed and folder settings are pages that submit", async ({ browser }, testInfo) => {
  test.skip(scripted(testInfo), "with JavaScript they open in a dialog");
  const { context, page } = await openFresh(browser, testInfo, "no-js-forms");
  const done = watchErrors(page);
  const sidebar = page.locator("#sidebar");
  const follow = async (name: string, url: RegExp) => {
    if (width(testInfo) < 1200) await openDrawer(page);
    await sidebar.getByRole("link", { name }).click();
    await expect(page).toHaveURL(url);
  };
  await page.goto("/unread");

  await follow("Add a feed", /\/feeds\/new$/);
  await page.getByLabel("Website or feed address").fill(`${FIXTURES}/feeds/shell.xml`);
  await page.getByRole("button", { name: "Add feed" }).click();
  await expect(page).toHaveURL(/\/feeds\/\d+$/);
  await expect(page.getByRole("heading", { level: 1, name: "Field Notes" })).toBeVisible();
  const feedPath = new URL(page.url()).pathname;

  await follow("New folder", /\/folders\/new$/);
  await page.getByLabel("Name").fill("Reading");
  await page.getByRole("button", { name: "Create folder" }).click();
  await expect(page).toHaveURL(/\/folders\/\d+$/);
  await expect(page.getByRole("heading", { level: 1, name: "Reading" })).toBeVisible();
  const folderPath = new URL(page.url()).pathname;

  await follow("Import OPML", /\/opml$/);
  const opml = `<?xml version="1.0"?><opml version="2.0"><head><title>t</title></head><body>
    <outline text="Field Notes again" type="rss" xmlUrl="${FIXTURES}/feeds/shell.xml?copy=1"/></body></opml>`;
  await page.getByLabel(/Drop an OPML file/).setInputFiles({ name: "feeds.opml", mimeType: "text/x-opml", buffer: Buffer.from(opml) });
  await page.getByRole("button", { name: "Import" }).click();
  await expect(page.getByText("Imported feeds: 1")).toBeVisible();
  await page.getByRole("link", { name: "Go to your articles" }).click();
  await expect(page).toHaveURL(/\/unread$/);

  // Folder and feed settings, delete folder and unsubscribe are pages too.
  const actions = page.locator(".app-list-actions");
  await page.goto(folderPath);
  await actions.getByRole("link", { name: "Folder settings" }).click();
  await expect(page).toHaveURL(/\/folders\/\d+\/edit$/);
  await page.getByLabel("Name", { exact: true }).fill("Morning");
  await page.getByRole("button", { name: "Save" }).click();
  await expect(page).toHaveURL(/\/folders\/\d+\/edit\?saved=1$/);
  await expect(page.getByText("Saved.")).toBeVisible();
  await page.goto(folderPath);
  await actions.getByRole("link", { name: "Delete folder" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Delete folder" })).toBeVisible();
  await page.getByRole("link", { name: "Cancel" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Morning" })).toBeVisible();
  await actions.getByRole("link", { name: "Delete folder" }).click();
  await page.getByRole("button", { name: "Yes, delete" }).click();
  await expect(page).toHaveURL(/\/unread$/);

  await page.goto(feedPath);
  await actions.getByRole("link", { name: "Unsubscribe" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Unsubscribe" })).toBeVisible();
  await page.getByRole("button", { name: "Yes, unsubscribe" }).click();
  await expect(page).toHaveURL(/\/unread$/);
  done();
  await context.close();
});
