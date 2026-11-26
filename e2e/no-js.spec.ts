import { expect, test } from "@playwright/test";
import { openAs, openDrawer, submitForm, watchErrors } from "./support/contexts";
import { FIXTURES } from "./support/feeds";
import { PASSWORD, freshEmail } from "./support/users";

// ADR-0020: a whole visit without JavaScript, every step a plain link or form.
test("without JavaScript: sign in, add a feed, read, star, mark unread, mark all read, sign out", async ({ browser }, testInfo) => {
  test.skip(testInfo.project.use.javaScriptEnabled !== false, "the no-js-* projects only");
  const phone = testInfo.project.use.viewport!.width < 768;
  const email = freshEmail(testInfo, "no-js");
  const { context, page } = await openAs(browser, testInfo, "anonymous");
  await submitForm(page, "/sign-up", "/sign-up", { email, password: PASSWORD });
  await context.clearCookies(); // signed out again: the visit starts at the sign-in form
  const done = watchErrors(page);
  const count = (list: string) => page.locator(`#sidebar a.nav-link[href="/${list}"] .nav-count`);
  const first = page.locator(".article-preview", { hasText: "The quiet rewards of getting outside" });

  await page.goto("/");
  await expect(page).toHaveURL(/\/sign-in$/);
  await page.getByLabel("E-mail").fill(email);
  await page.getByLabel("Password").fill(PASSWORD);
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Unread" })).toBeVisible();

  if (phone) await openDrawer(page);
  await page.locator("#sidebar").getByRole("link", { name: "Add a feed" }).click();
  await page.getByLabel("Website or feed address").fill(`${FIXTURES}/feeds/shell.xml`);
  await page.getByRole("button", { name: "Add feed" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Field Notes" })).toBeVisible();
  const unread = Number(await count("unread").textContent());
  expect(unread).toBeGreaterThan(1);

  await first.click();
  await expect(page.getByRole("heading", { level: 1, name: "The quiet rewards of getting outside" })).toBeVisible();
  await expect(count("unread")).toHaveText(String(unread - 1));

  await page.getByRole("button", { name: "Star" }).click();
  await expect(page.getByRole("button", { name: "Star" })).toHaveAttribute("aria-pressed", "true");
  await expect(count("starred")).toHaveText("1");

  await page.getByRole("button", { name: "Mark unread" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Field Notes" })).toBeVisible();
  await expect(first.locator(".unread-dot")).toHaveCount(1);
  await expect(count("unread")).toHaveText(String(unread));

  // "Mark all read" opens its confirmation as a platform popover, which needs no script.
  await page.locator(".app-list-actions").getByRole("button", { name: "Mark all read" }).click();
  await page.locator("#mark-read-confirm").getByRole("button", { name: "Mark all read" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Field Notes" })).toBeVisible();
  await expect(count("unread")).toHaveCount(0);
  await expect(page.locator(".article-preview .unread-dot")).toHaveCount(0);

  if (phone) await openDrawer(page);
  await page.locator("#sidebar").getByRole("button", { name: "Sign out" }).click();
  await expect(page).toHaveURL(/\/sign-in$/);
  expect((await page.request.get("/unread", { maxRedirects: 0 })).status()).toBe(302);
  done();
  await context.close();
});
