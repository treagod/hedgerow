import fs from "node:fs";
import path from "node:path";
import type { Page, TestInfo } from "@playwright/test";

export async function shot(
  page: Page,
  testInfo: TestInfo,
  name: string
): Promise<void> {
  if (process.env.E2E_SCREENSHOTS !== "1") {
    return;
  }

  const dir = path.join("tmp", "screenshots", testInfo.project.name);
  fs.mkdirSync(dir, { recursive: true });
  await page.screenshot({
    path: path.join(dir, `${name}.png`),
    fullPage: true,
    animations: "disabled", // the drawer and the dialog slide in: show where they end up
  });
}
