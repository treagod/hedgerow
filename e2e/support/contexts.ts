import { expect, type Browser, type BrowserContext, type BrowserContextOptions, type Page, type TestInfo } from "@playwright/test";
import { PASSWORD, freshEmail, storageState, themeFor } from "./users";

// A new context with the project's options (viewport, colour scheme, JavaScript on or off), signed
// in as the admin, as the project's theme user, or signed out.
export async function openAs(
  browser: Browser,
  testInfo: TestInfo,
  who: "admin" | "theme" | "anonymous"
): Promise<{ context: BrowserContext; page: Page }> {
  const state = who === "admin" ? storageState("admin") : who === "theme" ? storageState(themeFor(testInfo)) : undefined;
  return openWith(browser, testInfo, state);
}

// The same, with a given session (a deep link opened in a second browser).
export async function openWith(
  browser: Browser,
  testInfo: TestInfo,
  state?: BrowserContextOptions["storageState"]
): Promise<{ context: BrowserContext; page: Page }> {
  const use = testInfo.project.use;
  const context = await browser.newContext({
    baseURL: use.baseURL,
    viewport: use.viewport,
    colorScheme: use.colorScheme,
    javaScriptEnabled: use.javaScriptEnabled,
    isMobile: use.isMobile,
    hasTouch: use.hasTouch,
    storageState: state,
  });
  return { context, page: await context.newPage() };
}

// Collects responses ≥ 400, page errors and console errors while a page is used. *ignore* skips
// URLs that are expected to fail (and their console lines), such as proxied images of a fixture
// feed whose image host does not exist.
export function watchErrors(page: Page, ignore?: RegExp): () => void {
  const problems: string[] = [];
  const counts = (text: string) => !ignore?.test(text);
  page.on("response", (r) => r.status() >= 400 && counts(r.url()) && problems.push(`${r.status()} ${r.url()}`));
  page.on("pageerror", (e) => problems.push(String(e)));
  page.on("console", (m) => m.type() === "error" && counts(`${m.text()} ${m.location().url}`) && problems.push(m.text()));
  return () => expect(problems).toEqual([]);
}

// Posts *form* to *action* with the CSRF token of *formPage*, as the page's user; expects a redirect.
export async function submitForm(page: Page, formPage: string, action: string, form: Record<string, string>): Promise<string> {
  const html = await (await page.request.get(formPage)).text();
  const csrftoken = html.match(/name="csrftoken" value="([^"]+)"/)?.[1];
  if (!csrftoken) throw new Error(`No CSRF token on ${formPage}`);
  const response = await page.request.post(action, { form: { ...form, csrftoken }, maxRedirects: 0 });
  const location = response.headers()["location"];
  if (response.status() !== 302 || !location) {
    throw new Error(`POST ${action} answered ${response.status()}: ${(await response.text()).slice(0, 500)}`);
  }
  return location;
}

// A new context signed in as a fresh account with the project's theme, for tests that change
// read state: the shared theme users must stay as they are.
export async function openFresh(
  browser: Browser,
  testInfo: TestInfo,
  label: string
): Promise<{ context: BrowserContext; page: Page }> {
  const { context, page } = await openAs(browser, testInfo, "anonymous");
  await submitForm(page, "/sign-up", "/sign-up", { email: freshEmail(testInfo, label), password: PASSWORD });
  const theme = themeFor(testInfo);
  if (theme !== "system") await submitForm(page, "/settings", "/settings/theme", { theme });
  return { context, page };
}

// Opens the sidebar drawer (below 1200 px) and waits until it has slid in: without JavaScript,
// Playwright's click does not get past a moving element.
export async function openDrawer(page: Page): Promise<void> {
  await page.getByRole("button", { name: "Show feeds" }).click();
  await page.locator("#sidebar-drawer").evaluate((drawer) => Promise.all(drawer.getAnimations().map((a) => a.finished)));
}
