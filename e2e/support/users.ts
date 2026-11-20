import type { TestInfo } from "@playwright/test";

// Synthetic accounts for the e2e database (bin/e2e-server creates the admin).
export const PASSWORD = "e2e synthetic passphrase";
export const ADMIN_EMAIL = "admin@example.test";

export type Theme = "light" | "dark" | "system";
export const THEME_USERS: Record<Theme, string> = {
  light: "light@example.test",
  dark: "dark@example.test",
  system: "system@example.test",
};

export function storageState(name: "admin" | Theme): string {
  return `tmp/e2e/${name}.json`;
}

// The shared user whose theme matches the project: desktop-dark → dark, desktop-system-dark → system.
export function themeFor(testInfo: TestInfo): Theme {
  const name = testInfo.project.name;
  if (name.includes("system")) return "system";
  return name.includes("dark") ? "dark" : "light";
}

// A fresh account for flows that sign out or change settings, unique per test and project.
export function freshEmail(testInfo: TestInfo, label: string): string {
  const id = `${testInfo.project.name}-${label}-${Date.now()}-${testInfo.workerIndex}`;
  return `${id.replace(/[^a-z0-9-]/gi, "").toLowerCase()}@example.test`;
}
