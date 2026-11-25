import type { Page } from "@playwright/test";
import { submitForm } from "./contexts";

// The fixture server bin/e2e-server allows (ADR-0020).
export const FIXTURES = "http://127.0.0.1:4599";

// Subscribes the page's user to a fixture feed (again: the same subscription) and returns its id.
export async function addFixtureFeed(page: Page, path: string): Promise<string> {
  const location = await submitForm(page, "/feeds/new", "/feeds/new", { url: `${FIXTURES}${path}` });
  return location.split("/").pop()!;
}

// Creates a folder for the page's user and returns its id; *name* must be new for that user.
export async function addFolder(page: Page, name: string): Promise<string> {
  const location = await submitForm(page, "/folders/new", "/folders/new", { name });
  return location.split("/").pop()!;
}
