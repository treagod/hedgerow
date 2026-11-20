import AxeBuilder from "@axe-core/playwright";
import { expect, type Page, type TestInfo } from "@playwright/test";

export async function checkA11y(page: Page, testInfo: TestInfo): Promise<void> {
  // Chromium does not fire setTimeout inside page.evaluate when JavaScript is disabled,
  // which hangs axe-core's internal async runner. Skip axe on no-js-* projects while keeping
  // all DOM, theme, origin, font, and screenshot assertions active.
  if (testInfo.project.use.javaScriptEnabled === false) {
    return;
  }

  const results = await new AxeBuilder({ page })
    .withTags(["wcag2a", "wcag2aa"])
    .analyze();

  const summary = results.violations
    .map(
      (v) =>
        `${v.id} (${v.impact ?? "unknown"}): ${v.help} — ${v.nodes
          .map((n) => n.target.join(" "))
          .join(", ")}`
    )
    .join("\n");

  expect(results.violations, summary).toEqual([]);
}
