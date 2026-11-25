import { expect, test } from "@playwright/test";
import { checkA11y } from "./support/a11y";
import { openAs, watchErrors } from "./support/contexts";
import { themeFor } from "./support/users";
import { shot } from "./support/screenshots";
import { addFixtureFeed, addFolder } from "./support/feeds";
import type { Page, TestInfo } from "@playwright/test";

const DARK_CANVAS = "rgb(16, 27, 22)";
const LIGHT_CANVAS = "rgb(247, 246, 241)";

type Path = string | ((page: Page, testInfo: TestInfo) => Promise<string>);

const PAGES: { name: string; path: Path; as: "admin" | "theme" | "anonymous"; heading: string | RegExp }[] = [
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
    path: async (page) => {
      const list = await page.request.get(`/feeds/${await addFixtureFeed(page, "/feeds/shell.xml")}?show=all`);
      return (await list.text()).match(/href="(\/feeds\/\d+\/entries\/\d+\?show=all)"/)![1];
    },
    as: "theme",
    heading: "The quiet rewards of getting outside",
  },
  { name: "starred", path: "/starred", as: "theme", heading: "Starred" },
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
    path: async (page, testInfo) => `/folders/${await addFolder(page, `List ${testInfo.project.name} ${Date.now()}`)}`,
    as: "theme",
    heading: /^List /,
  },
];

for (const { name, path, as, heading } of PAGES) {
  test(`${name} renders, follows the theme and passes axe`, async ({ browser }, testInfo) => {
    const { context, page } = await openAs(browser, testInfo, as);
    const done = watchErrors(page);
    const target = typeof path === "string" ? path : await path(page, testInfo);
    const response = await page.goto(target, { waitUntil: "networkidle" });
    expect(response?.status()).toBe(200);
    await expect(page.getByRole("heading", { level: 1, name: heading })).toBeVisible();

    // The theme user's choice is on <html>; everyone else follows the colour scheme.
    const theme = as === "theme" ? themeFor(testInfo) : "system";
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

    await checkA11y(page, testInfo);
    await shot(page, testInfo, name);
    done();
    await context.close();
  });
}
