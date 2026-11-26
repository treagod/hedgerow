import { defineConfig } from "@playwright/test";

export default defineConfig({
  testDir: "./e2e",
  testIgnore: "container.spec.ts", // bin/smoke-container runs it against the image (e2e/container.config.ts)
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  retries: 0,
  reporter: "list",
  globalSetup: "./e2e/global-setup.ts",

  use: {
    baseURL: "http://127.0.0.1:8100",
    trace: "retain-on-failure",
  },

  webServer: [
    {
      command: "./bin/fixture-server",
      url: "http://127.0.0.1:4599/health",
      reuseExistingServer: false,
      timeout: 60_000,
    },
    {
      command: "./bin/e2e-server",
      url: "http://127.0.0.1:8100/health",
      reuseExistingServer: false,
      timeout: 180_000, // A standalone Playwright run may have to build the optimized server.
    },
  ],

  projects: [
    {
      name: "desktop-light",
      use: {
        browserName: "chromium",
        viewport: { width: 1440, height: 900 },
        colorScheme: "light",
      },
    },
    {
      name: "desktop-dark",
      use: {
        browserName: "chromium",
        viewport: { width: 1440, height: 900 },
        colorScheme: "dark",
      },
    },
    {
      name: "tablet-light",
      use: {
        browserName: "chromium",
        viewport: { width: 1024, height: 768 },
        colorScheme: "light",
      },
    },
    {
      name: "tablet-dark",
      use: {
        browserName: "chromium",
        viewport: { width: 1024, height: 768 },
        colorScheme: "dark",
      },
    },
    {
      name: "phone-light",
      use: {
        browserName: "chromium",
        viewport: { width: 390, height: 844 },
        hasTouch: true,
        isMobile: true,
        colorScheme: "light",
      },
    },
    {
      name: "phone-dark",
      use: {
        browserName: "chromium",
        viewport: { width: 390, height: 844 },
        hasTouch: true,
        isMobile: true,
        colorScheme: "dark",
      },
    },
    {
      name: "desktop-system-dark",
      use: {
        browserName: "chromium",
        viewport: { width: 1440, height: 900 },
        colorScheme: "dark",
      },
    },
    {
      name: "no-js-desktop",
      use: {
        browserName: "chromium",
        viewport: { width: 1440, height: 900 },
        colorScheme: "light",
        javaScriptEnabled: false,
      },
    },
    {
      name: "no-js-phone",
      use: {
        browserName: "chromium",
        viewport: { width: 390, height: 844 },
        hasTouch: true,
        isMobile: true,
        colorScheme: "light",
        javaScriptEnabled: false,
      },
    },
  ],
});
