import { expect, test, type Page } from "@playwright/test";
import { watchErrors } from "./support/contexts";

// Run by bin/smoke-container against the image (ADR-0016): the single container, deploy/compose.yml
// over HTTPS, compose with an external worker, and a database upgraded from the previous release.
// SMOKE_URL, SMOKE_EMAIL and SMOKE_PASSWORD say where and as whom; @fresh adds SMOKE_FEED, @kept
// expects every text in SMOKE_EXPECT (separated by "|") on /unread. With SMOKE_STATE (a session
// that @session saved to SMOKE_STATE_OUT) @open and @kept start signed in instead of signing in.
function env(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`${name} is not set (bin/smoke-container sets it)`);
  return value;
}
// The test feed's images name feeds.example, which does not exist; the image proxy answers an error.
const MISSING_IMAGES = /aHR0cHM6Ly9mZWVkcy5leGFtcGxl/;

async function signIn(page: Page): Promise<void> {
  await page.goto("/sign-in");
  await page.getByLabel("E-mail").fill(env("SMOKE_EMAIL"));
  await page.getByLabel("Password").fill(env("SMOKE_PASSWORD"));
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page).toHaveURL(/\/unread$/);
}

// A saved session must still be valid: /unread, not a redirect to /sign-in.
async function signedIn(page: Page): Promise<void> {
  await page.goto("/unread");
  await expect(page).toHaveURL(/\/unread$/);
}

// By its form, not its label: the upgrade check's reader uses German.
async function signOut(page: Page): Promise<void> {
  await page.locator('#sidebar form[action="/sign-out"] button').click();
  await expect(page).toHaveURL(/\/sign-in$/);
}

test("@fresh the admin adds a feed, reads it and asks for a fetch", async ({ page, context }) => {
  const done = watchErrors(page, MISSING_IMAGES);
  await signIn(page);

  await page.goto("/feeds/new");
  await page.getByLabel("Website or feed address").fill(env("SMOKE_FEED"));
  await page.getByRole("button", { name: "Add feed" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Hedgerow Test Feed" })).toBeVisible();
  const feedPath = new URL(page.url()).pathname;

  await page.getByRole("link", { name: /Second post/ }).first().click();
  await expect(page.locator("#reader-title")).toHaveText("Second post");

  // "Fetch now" makes the feed due; bin/smoke-container then checks who fetched it.
  await page.goto(`${feedPath}/edit`);
  await page.getByRole("button", { name: "Fetch now" }).click();
  await expect(page.getByText("The feed is due now.")).toBeVisible();

  // Decided by the address the run was given, not by where the page ended up.
  if (new URL(env("SMOKE_URL")).protocol === "https:") {
    const response = await page.goto("/unread");
    expect(new URL(page.url()).protocol).toBe("https:");
    expect(response?.headers()["strict-transport-security"]).toBe("max-age=31536000");
    const cookies = await context.cookies();
    expect(cookies.map((c) => c.name)).toEqual(expect.arrayContaining(["hedgerow_session", "csrftoken"]));
    for (const cookie of cookies) expect(cookie.secure, `${cookie.name} is not Secure`).toBe(true);
  }

  await signOut(page);
  done();
});

test("@session a user signs in and keeps the session for later steps", async ({ page, context }) => {
  const done = watchErrors(page, MISSING_IMAGES);
  await signIn(page);
  await context.storageState({ path: env("SMOKE_STATE_OUT") });
  done();
});

test("@open a signed-in user opens an entry", async ({ page }) => {
  const done = watchErrors(page, MISSING_IMAGES);
  await signedIn(page);
  await page.getByRole("link", { name: env("SMOKE_OPEN") }).first().click();
  await expect(page.locator("#reader-title")).toHaveText(env("SMOKE_OPEN"));
  done();
});

test("@kept a user finds their entries again", async ({ page }) => {
  const done = watchErrors(page, MISSING_IMAGES);
  const saved = Boolean(process.env.SMOKE_STATE);
  if (saved) await signedIn(page);
  else await signIn(page);
  for (const text of env("SMOKE_EXPECT").split("|")) {
    await expect(page.getByText(text, { exact: true }).first()).toBeVisible();
  }
  if (!saved) await signOut(page);
  done();
});
