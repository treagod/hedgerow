import { expect, test } from "@playwright/test";
import { checkA11y } from "./support/a11y";
import { shot } from "./support/screenshots";

const DARK_CANVAS_RGB = "rgb(16, 27, 22)";
const LIGHT_CANVAS_RGB = "rgb(247, 246, 241)";

test("/sign-in renders the auth layout, theme, fonts, same-origin assets, and passes axe", async ({
  page,
}, testInfo) => {
  const requestOrigins: string[] = [];
  const failedResponses: string[] = [];
  const pageErrors: string[] = [];
  const consoleErrors: string[] = [];

  page.on("request", (request) => {
    requestOrigins.push(request.url());
  });
  page.on("response", (response) => {
    if (response.status() >= 400) {
      failedResponses.push(`${response.status()} ${response.url()}`);
    }
  });
  page.on("pageerror", (error) => {
    pageErrors.push(String(error));
  });
  page.on("console", (msg) => {
    if (msg.type() === "error") {
      consoleErrors.push(msg.text());
    }
  });

  const response = await page.goto("/sign-in", { waitUntil: "networkidle" });
  expect(response?.status()).toBe(200);
  expect(failedResponses).toEqual([]);
  expect(pageErrors).toEqual([]);
  expect(consoleErrors).toEqual([]);

  if (testInfo.project.use.javaScriptEnabled !== false) {
    const turboType = await page.evaluate(() => typeof (window as unknown as { Turbo?: unknown }).Turbo);
    expect(turboType, "Turbo did not initialize").toBe("object");
  }

  const baseOrigin = new URL(page.url()).origin;
  expect(requestOrigins.length).toBeGreaterThan(0);
  for (const url of requestOrigins) {
    expect(new URL(url).origin, `External request detected: ${url}`).toBe(
      baseOrigin
    );
  }

  // Auth layout elements: leaf mark, wordmark, heading.
  const leafMark = page.locator(".app-auth .brand img");
  await expect(leafMark).toBeVisible();
  await expect(leafMark).toHaveAttribute("alt", "");
  const naturalWidth = await leafMark.evaluate(
    (img) => (img as HTMLImageElement).naturalWidth
  );
  expect(naturalWidth).toBeGreaterThan(0);

  await expect(page.locator(".app-auth .brand")).toContainText("hedgerow");
  await expect(page.locator("h1")).toBeVisible();
  await expect(page.locator("h1")).toContainText("Sign in to hedgerow");

  // Theme check via colorScheme (no user account yet in Phase 1.0).
  const isDark = testInfo.project.use.colorScheme === "dark";
  const bodyBg = await page.evaluate(
    () => getComputedStyle(document.body).backgroundColor
  );
  expect(bodyBg).toBe(isDark ? DARK_CANVAS_RGB : LIGHT_CANVAS_RGB);

  // Fonts check (Inter for UI, Fraunces for display/wordmark).
  const fontsLoaded = await page.evaluate(async () => {
    await document.fonts.ready;
    const loadedFamilies = Array.from(document.fonts)
      .filter((face) => face.status === "loaded")
      .map((face) => face.family.replace(/^["']|["']$/g, ""));
    return {
      inter: document.fonts.check('16px "Inter"') && loadedFamilies.includes("Inter"),
      fraunces: document.fonts.check('700 24px "Fraunces"') && loadedFamilies.includes("Fraunces"),
    };
  });
  expect(fontsLoaded.inter, "Inter font did not load").toBe(true);
  expect(fontsLoaded.fraunces, "Fraunces font did not load").toBe(true);

  await checkA11y(page, testInfo);
  await shot(page, testInfo, "sign-in");
});
