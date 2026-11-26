import { defineConfig } from "@playwright/test";

// e2e/container.spec.ts against a Hedgerow container that bin/smoke-container started (ADR-0016,
// Phase 1.6). No web server and no global setup of its own; not part of bin/test-all.
export default defineConfig({
  testDir: "./",
  testMatch: "container.spec.ts",
  workers: 1,
  retries: 0,
  reporter: "list",
  use: {
    baseURL: process.env.SMOKE_URL,
    ignoreHTTPSErrors: true, // Caddy's local CA for localhost
    browserName: "chromium",
    viewport: { width: 1440, height: 900 },
    trace: "retain-on-failure",
    // A session saved by @session (the upgrade check carries it from the old release to the new).
    storageState: process.env.SMOKE_STATE || undefined,
  },
});
