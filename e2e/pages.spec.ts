import { expect, test } from "@playwright/test";
import { checkA11y } from "./support/a11y";
import { openAs, watchErrors } from "./support/contexts";
import { themeFor } from "./support/users";
import { shot } from "./support/screenshots";

const DARK_CANVAS = "rgb(16, 27, 22)";
const LIGHT_CANVAS = "rgb(247, 246, 241)";

const PAGES = [
  { name: "sign-in", path: "/sign-in", as: "anonymous", heading: "Sign in to hedgerow" },
  { name: "sign-up", path: "/sign-up", as: "anonymous", heading: "Create your account" },
  { name: "settings", path: "/settings", as: "theme", heading: "Settings" },
  { name: "admin-users", path: "/admin/users", as: "admin", heading: "Users" },
  { name: "admin-invitations", path: "/admin/invitations", as: "admin", heading: "Invitations" },
] as const;

for (const { name, path, as, heading } of PAGES) {
  test(`${name} renders, follows the theme and passes axe`, async ({ browser }, testInfo) => {
    const { context, page } = await openAs(browser, testInfo, as);
    const done = watchErrors(page);
    const response = await page.goto(path, { waitUntil: "networkidle" });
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
