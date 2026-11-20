import { expect, type Browser, type BrowserContext, type Page, type TestInfo } from "@playwright/test";
import { storageState, themeFor } from "./users";

// A new context with the project's options (viewport, colour scheme, JavaScript on or off), signed
// in as the admin, as the project's theme user, or signed out.
export async function openAs(
  browser: Browser,
  testInfo: TestInfo,
  who: "admin" | "theme" | "anonymous"
): Promise<{ context: BrowserContext; page: Page }> {
  const use = testInfo.project.use;
  const context = await browser.newContext({
    baseURL: use.baseURL,
    viewport: use.viewport,
    colorScheme: use.colorScheme,
    javaScriptEnabled: use.javaScriptEnabled,
    isMobile: use.isMobile,
    hasTouch: use.hasTouch,
    storageState:
      who === "admin" ? storageState("admin") : who === "theme" ? storageState(themeFor(testInfo)) : undefined,
  });
  return { context, page: await context.newPage() };
}

// Collects responses ≥ 400, page errors and console errors while a page is used.
export function watchErrors(page: Page): () => void {
  const problems: string[] = [];
  page.on("response", (r) => r.status() >= 400 && problems.push(`${r.status()} ${r.url()}`));
  page.on("pageerror", (e) => problems.push(String(e)));
  page.on("console", (m) => m.type() === "error" && problems.push(m.text()));
  return () => expect(problems).toEqual([]);
}
