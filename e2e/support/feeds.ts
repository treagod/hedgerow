import type { Page } from "@playwright/test";

// The fixture server bin/e2e-server allows (ADR-0020).
export const FIXTURES = "http://127.0.0.1:4599";

async function post(page: Page, form: string, action: string, data: Record<string, string>): Promise<string> {
  const html = await (await page.request.get(form)).text();
  const csrftoken = html.match(/name="csrftoken" value="([^"]+)"/)?.[1];
  if (!csrftoken) throw new Error(`No CSRF token on ${form}`);
  const response = await page.request.post(action, { form: { ...data, csrftoken }, maxRedirects: 0 });
  const location = response.headers()["location"];
  if (response.status() !== 302 || !location) {
    throw new Error(`POST ${action} answered ${response.status()}: ${(await response.text()).slice(0, 500)}`);
  }
  return location;
}

// Subscribes the page's user to a fixture feed (again: the same subscription) and returns its id.
export async function addFixtureFeed(page: Page, path: string): Promise<string> {
  const location = await post(page, "/feeds/new", "/feeds/new", { url: `${FIXTURES}${path}` });
  return location.split("/").pop()!;
}

// Creates a folder for the page's user and returns its id; *name* must be new for that user.
export async function addFolder(page: Page, name: string): Promise<string> {
  const location = await post(page, "/folders/new", "/folders/new", { name });
  return location.split("/").pop()!;
}
