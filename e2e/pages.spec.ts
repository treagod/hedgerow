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

const PAGES: { name: string; path: Path; as: "admin" | "theme" | "anonymous"; heading: string }[] = [
  { name: "sign-in", path: "/sign-in", as: "anonymous", heading: "Sign in to hedgerow" },
  { name: "sign-up", path: "/sign-up", as: "anonymous", heading: "Create your account" },
  { name: "settings", path: "/settings", as: "theme", heading: "Settings" },
  { name: "admin-users", path: "/admin/users", as: "admin", heading: "Users" },
  { name: "admin-invitations", path: "/admin/invitations", as: "admin", heading: "Invitations" },
  { name: "feed-new", path: "/feeds/new", as: "theme", heading: "Add a feed" },
  {
    name: "feed-edit",
    path: async (page) => `/feeds/${await addFixtureFeed(page, "/feeds/atom.xml")}/edit`,
    as: "theme",
    heading: "Feed settings",
  },
  { name: "folder-new", path: "/folders/new", as: "theme", heading: "New folder" },
  {
    name: "folder-edit",
    path: async (page, testInfo) => `/folders/${await addFolder(page, `Folder ${testInfo.project.name} ${Date.now()}`)}/edit`,
    as: "theme",
    heading: "Folder",
  },
  { name: "opml", path: "/opml", as: "theme", heading: "Import and export" },
];

for (const { name, path, as, heading } of PAGES) {
  test(`${name} renders, follows the theme and passes axe`, async ({ browser }, testInfo) => {
    const { context, page } = await openAs(browser, testInfo, as);
    const done = watchErrors(page);
    const target = typeof path === "string" ? path : await path(page, testInfo);
    const response = await page.goto(target, { waitUntil: "networkidle" });
    expect(response?.status()).toBe(200);
    await expect(page.locator("h1")).toHaveText(heading);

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
