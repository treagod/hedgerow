import { expect, test, type Page } from "@playwright/test";
import { openAs, openDrawer, watchErrors } from "./support/contexts";
import { PASSWORD, freshEmail } from "./support/users";

async function signUp(page: Page, email: string, path = "/sign-up"): Promise<void> {
  await page.goto(path);
  await page.getByLabel("E-mail").fill(email);
  await page.getByLabel("Password", { exact: true }).fill(PASSWORD);
  await page.getByRole("button", { name: "Create account" }).click();
  await expect(page).toHaveURL(/\/unread$/);
  await expect(page.getByRole("heading", { level: 1, name: "Unread" })).toBeVisible();
  // The account steps below start from the settings page.
  await page.goto("/settings");
  await expect(page.locator("h1")).toHaveText("Settings");
}

// "Sign out" is in the sidebar, a drawer below 1200 px.
async function signOut(page: Page): Promise<void> {
  if (await page.getByRole("button", { name: "Show feeds" }).isVisible()) await openDrawer(page);
  await page.locator("#sidebar").getByRole("button", { name: "Sign out" }).click();
  await expect(page).toHaveURL(/\/sign-in$/);
}

function section(page: Page, heading: string) {
  return page.locator("section", { has: page.getByRole("heading", { name: heading, exact: true }) });
}

test("an admin creates an invitation and a second browser signs up with its link", async ({ browser }, testInfo) => {
  const admin = await openAs(browser, testInfo, "admin");
  const done = watchErrors(admin.page);
  await admin.page.goto("/admin/invitations");
  await admin.page.getByRole("button", { name: "Create invitation" }).click();
  const link = await admin.page.locator("#invitation-link").inputValue();
  expect(link).toMatch(/\/sign-up\?invite=[A-Za-z0-9_-]{43}$/);
  expect(new URL(link).origin).toBe(new URL(admin.page.url()).origin);
  done();

  const guest = await openAs(browser, testInfo, "anonymous");
  await signUp(guest.page, freshEmail(testInfo, "invited"), link);

  // Single use is in registration_spec.cr; the e2e server runs in `open` mode.
  await admin.page.goto("/admin/invitations");
  await expect(admin.page.locator("table")).toContainText("Used");
  await Promise.all([admin.context.close(), guest.context.close()]);
});

test("signs up, signs out and signs in again", async ({ browser }, testInfo) => {
  const { context, page } = await openAs(browser, testInfo, "anonymous");
  const done = watchErrors(page);
  const email = freshEmail(testInfo, "cycle");
  await signUp(page, email);
  await signOut(page);

  await page.goto("/settings");
  await expect(page).toHaveURL(/\/sign-in$/);
  done();

  // A wrong password answers 422 with the message, which the browser logs as an error.
  await page.getByLabel("E-mail").fill(email);
  await page.getByLabel("Password").fill("not the password at all");
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page.getByText("The e-mail address or the password is wrong.")).toBeVisible();

  const doneAfter = watchErrors(page);
  await page.getByLabel("Password").fill(PASSWORD);
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page).toHaveURL(/\/unread$/);
  doneAfter();
  await context.close();
});

test("a theme change persists over reload and on the sign-in page after signing out", async ({ browser }, testInfo) => {
  const { context, page } = await openAs(browser, testInfo, "anonymous");
  const done = watchErrors(page);
  await signUp(page, freshEmail(testInfo, "theme"));
  const html = page.locator("html");
  await expect(html).not.toHaveAttribute("data-theme", /./);

  // A click applies the theme; there is no separate button.
  const theme = section(page, "Theme");
  await theme.getByRole("button", { name: "Dark" }).click();
  await expect(page).toHaveURL(/\/settings\?saved=1$/);
  await expect(html).toHaveAttribute("data-theme", "dark");
  await expect(page.locator("body")).toHaveCSS("background-color", "rgb(16, 27, 22)");

  await page.reload();
  await expect(html).toHaveAttribute("data-theme", "dark");
  await expect(theme.getByRole("button", { name: "Dark" })).toHaveAttribute("aria-pressed", "true");

  await signOut(page);
  await expect(html).toHaveAttribute("data-theme", "dark");
  await expect(page.locator("body")).toHaveCSS("background-color", "rgb(16, 27, 22)");

  // An explicit theme renders one theme-color meta, without a media query.
  await expect(page.locator('meta[name="theme-color"]')).toHaveAttribute("content", "#101B16");
  done();
  await context.close();
});

test("German as the stored language", async ({ browser }, testInfo) => {
  const { context, page } = await openAs(browser, testInfo, "anonymous");
  const done = watchErrors(page);
  await signUp(page, freshEmail(testInfo, "de"));

  const language = section(page, "Language");
  await language.getByLabel("Language").selectOption("de");
  await language.getByRole("button", { name: "Save" }).click();
  await expect(page.locator("h1")).toHaveText("Einstellungen");
  await expect(page.locator("html")).toHaveAttribute("lang", "de");
  await expect(page.getByText("Gespeichert.")).toBeVisible();

  await page.reload();
  await expect(page.locator("h1")).toHaveText("Einstellungen");
  done();
  await context.close();
});
