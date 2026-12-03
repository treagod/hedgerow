import { expect, test } from "@playwright/test";
import { checkA11y } from "./support/a11y";
import { openAs, openDrawer, openFresh, submitForm, watchErrors } from "./support/contexts";
import { themeFor } from "./support/users";
import { shot } from "./support/screenshots";
import { addFixtureFeed, addFolder } from "./support/feeds";
import type { Page, TestInfo } from "@playwright/test";

const DARK_CANVAS = "rgb(16, 27, 22)";
const LIGHT_CANVAS = "rgb(247, 246, 241)";

type Path = string | ((page: Page, testInfo: TestInfo) => Promise<string>);

// `fresh`: a new account with the project's theme, for states the shared theme user must not get
// into. `only`: the projects the page exists in. `prepare`: runs on the loaded page, before axe and
// the screenshot (opens a drawer, a popover, a dialog). `status`: the answer, 200 unless given.
type Entry = {
  name: string;
  path: Path;
  as: "admin" | "theme" | "anonymous" | "fresh";
  heading: string | RegExp;
  status?: number;
  only?: (testInfo: TestInfo) => boolean;
  prepare?: (page: Page) => Promise<void>;
};

const scripted = (testInfo: TestInfo) => testInfo.project.use.javaScriptEnabled !== false;
const firstEntry = async (page: Page) => {
  const list = await page.request.get(`/feeds/${await addFixtureFeed(page, "/feeds/shell.xml")}?show=all`);
  return (await list.text()).match(/href="(\/feeds\/\d+\/entries\/\d+\?show=all)"/)![1];
};

const PAGES: Entry[] = [
  { name: "sign-in", path: "/sign-in", as: "anonymous", heading: "Sign in to hedgerow" },
  { name: "sign-up", path: "/sign-up", as: "anonymous", heading: "Create your account" },
  { name: "settings", path: "/settings", as: "theme", heading: "Settings" },
  { name: "admin-users", path: "/admin/users", as: "admin", heading: "Users" },
  { name: "admin-invitations", path: "/admin/invitations", as: "admin", heading: "Invitations" },
  { name: "feed-new", path: "/feeds/new", as: "theme", heading: "Add a feed" },
  {
    name: "feed-edit",
    path: async (page) => `/feeds/${await addFixtureFeed(page, "/feeds/shell.xml")}/edit`,
    as: "theme",
    heading: "Feed settings",
  },
  {
    name: "feed-unsubscribe",
    path: async (page) => `/feeds/${await addFixtureFeed(page, "/feeds/shell.xml")}/unsubscribe`,
    as: "theme",
    heading: "Unsubscribe",
  },
  { name: "folder-new", path: "/folders/new", as: "theme", heading: "New folder" },
  {
    name: "folder-edit",
    path: async (page, testInfo) => `/folders/${await addFolder(page, `Folder ${testInfo.project.name} ${Date.now()}`)}/edit`,
    as: "theme",
    heading: "Folder",
  },
  {
    name: "folder-delete",
    path: async (page, testInfo) => `/folders/${await addFolder(page, `Delete ${testInfo.project.name} ${Date.now()}`)}/delete`,
    as: "theme",
    heading: "Delete folder",
  },
  { name: "opml", path: "/opml", as: "theme", heading: "Import OPML" },
  // The reading lists and an open entry (ADR-0003); the opening flow is in shell.spec.ts, whose
  // screenshots are named "unread" and "entry".
  { name: "unread-page", path: "/unread", as: "theme", heading: "Unread" },
  {
    name: "entry-page",
    // The newest entry of shell.xml, opened from its feed's list (which marks it read).
    path: firstEntry,
    as: "theme",
    heading: "The quiet rewards of getting outside",
  },
  {
    name: "starred",
    // One starred article (a fresh account: the shared theme user's Starred stays empty).
    path: async (page) => {
      await addFixtureFeed(page, "/feeds/shell.xml");
      const id = (await (await page.request.get("/all")).text()).match(/href="\/all\/entries\/(\d+)"/)![1];
      await submitForm(page, "/all", `/entries/${id}/star`, { next: "/starred" });
      return "/starred";
    },
    as: "fresh",
    heading: "Starred",
    prepare: (page) => expect(page.locator(".article-preview")).toHaveCount(1),
  },
  { name: "today", path: "/today", as: "theme", heading: "Today" },
  { name: "all", path: "/all", as: "theme", heading: "All articles" },
  {
    name: "feed",
    path: async (page) => `/feeds/${await addFixtureFeed(page, "/feeds/shell.xml")}?show=all`,
    as: "theme",
    heading: "Field Notes",
  },
  {
    name: "folder",
    // A folder with a feed in it.
    path: async (page) => {
      const folder = await addFolder(page, "Morning reads");
      const feed = await addFixtureFeed(page, "/feeds/shell.xml");
      await submitForm(page, `/feeds/${feed}/edit`, `/feeds/${feed}/edit`, { title: "", folder_id: folder });
      return `/folders/${folder}?show=all`;
    },
    as: "fresh",
    heading: "Morning reads",
    prepare: (page) => expect(page.locator(".article-preview").first()).toBeVisible(),
  },
  // The empty states (ADR-0003).
  {
    name: "no-feeds-page",
    path: "/unread",
    as: "fresh",
    heading: "Unread",
    prepare: (page) => expect(page.getByRole("heading", { name: "No feeds yet" })).toBeVisible(),
  },
  {
    name: "unread-empty-page",
    path: async (page) => {
      await addFixtureFeed(page, "/feeds/shell.xml");
      const upTo = (await (await page.request.get("/unread")).text()).match(/name="up_to" value="(\d+)"/)![1];
      await submitForm(page, "/unread", "/unread/mark-read", { up_to: upTo });
      return "/unread";
    },
    as: "fresh",
    heading: "Unread",
    prepare: (page) => expect(page.getByRole("heading", { name: "All caught up" })).toBeVisible(),
  },
  {
    name: "starred-empty-page",
    path: async (page) => {
      await addFixtureFeed(page, "/feeds/shell.xml");
      return "/starred";
    },
    as: "fresh",
    heading: "Starred",
    prepare: (page) => expect(page.getByRole("heading", { name: "Nothing starred yet" })).toBeVisible(),
  },
  {
    name: "all-empty-page",
    // A feed outside the folder: without any feed the list says "No feeds yet".
    path: async (page) => {
      await addFixtureFeed(page, "/feeds/shell.xml");
      return `/folders/${await addFolder(page, "Empty")}?show=all`;
    },
    as: "fresh",
    heading: "Empty",
    prepare: (page) => expect(page.getByRole("heading", { name: "No articles here" })).toBeVisible(),
  },
  // Open drawers, popovers and dialogs; the 1.4 dialogs are shell.spec.ts's modal-* screenshots.
  {
    name: "drawer-open-page",
    path: "/unread",
    as: "theme",
    heading: "Unread",
    only: (testInfo) => testInfo.project.use.viewport!.width < 1200,
    prepare: openDrawer,
  },
  {
    name: "mark-read-popover",
    path: async (page) => {
      await addFixtureFeed(page, "/feeds/shell.xml");
      return "/unread";
    },
    as: "fresh",
    heading: "Unread",
    prepare: async (page) => {
      await page.locator(".app-list-actions").getByRole("button", { name: "Mark all read" }).click();
      await expect(page.locator("#mark-read-confirm")).toBeVisible();
    },
  },
  {
    name: "keyboard-help",
    path: firstEntry,
    as: "fresh",
    heading: "The quiet rewards of getting outside",
    only: scripted,
    prepare: async (page) => {
      await page.keyboard.press("?");
      await expect(page.getByRole("dialog", { name: "Keyboard shortcuts" })).toBeVisible();
    },
  },
  {
    name: "reader-tooltip",
    path: firstEntry,
    as: "fresh",
    heading: "The quiet rewards of getting outside",
    only: (testInfo) => testInfo.project.use.viewport!.width >= 768, // a pointer to hover with
    prepare: async (page) => {
      await page.locator("#reader-star").hover();
      await expect.poll(() => page.locator("#reader-star").evaluate((el) => getComputedStyle(el, "::after").opacity)).toBe("1");
    },
  },
  // What the service worker shows offline for a page it has no copy of (ADR-0021).
  { name: "offline", path: "/offline", as: "theme", heading: "You are offline" },
  { name: "404", path: "/no-such-page", as: "theme", heading: "Page not found", status: 404 },
];

for (const { name, path, as, heading, status = 200, only, prepare } of PAGES) {
  test(`${name} renders, follows the theme and passes axe`, async ({ browser }, testInfo) => {
    test.skip(only !== undefined && !only(testInfo), "not in this project");
    const { context, page } = as === "fresh" ? await openFresh(browser, testInfo, name) : await openAs(browser, testInfo, as);
    const target = typeof path === "string" ? path : await path(page, testInfo);
    // An expected error status is not a problem; its URL and the console line about it are skipped.
    const done = watchErrors(page, status === 200 ? undefined : new RegExp(`${target}$`));
    const response = await page.goto(target, { waitUntil: "networkidle" });
    expect(response?.status()).toBe(status);
    await expect(page.getByRole("heading", { level: 1, name: heading })).toBeVisible();
    await prepare?.(page);

    // The theme user's choice is on <html>; everyone else follows the colour scheme.
    const theme = as === "theme" || as === "fresh" ? themeFor(testInfo) : "system";
    const html = page.locator("html");
    if (theme === "system") {
      await expect(html).not.toHaveAttribute("data-theme", /./);
    } else {
      await expect(html).toHaveAttribute("data-theme", theme);
    }
    const dark = theme === "dark" || (theme === "system" && testInfo.project.use.colorScheme === "dark");
    await expect(page.locator("body")).toHaveCSS("background-color", dark ? DARK_CANVAS : LIGHT_CANVAS);

    // No horizontal scrolling on any viewport.
    const overflow = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
    expect(overflow).toBeLessThanOrEqual(0);

    if (name === "admin-invitations") {
      await page.getByRole("button", { name: "Create invitation" }).click();
      await expect(page.locator("#invitation-link")).toBeVisible();
    }
    // Every control of the admin tables is in view without scrolling the table sideways (on phones
    // the rows are cards).
    if (name.startsWith("admin-")) {
      const width = testInfo.project.use.viewport!.width;
      for (const button of await page.locator(".app-table button").all()) {
        if (!(await button.isVisible())) continue; // in a closed popover
        const box = (await button.boundingBox())!;
        expect(box.x).toBeGreaterThanOrEqual(0);
        expect(box.x + box.width).toBeLessThanOrEqual(width);
      }
    }

    await checkA11y(page, testInfo);
    await shot(page, testInfo, name);
    done();
    await context.close();
  });
}
