import fs from "node:fs";
import { request, type APIRequestContext, type FullConfig } from "@playwright/test";
import { ADMIN_EMAIL, PASSWORD, THEME_USERS, storageState, type Theme } from "./support/users";

// Signs in the admin created by bin/e2e-server and signs up one user per theme. Each gets a
// storageState file; these shared accounts never sign out (sign-out deletes the session).
async function csrfToken(api: APIRequestContext, path: string): Promise<string> {
  const html = await (await api.get(path)).text();
  const match = html.match(/name="csrftoken" value="([^"]+)"/);
  if (!match) throw new Error(`No CSRF token on ${path}`);
  return match[1];
}

async function submit(api: APIRequestContext, page: string, action: string, form: Record<string, string>) {
  const csrftoken = await csrfToken(api, page);
  const response = await api.post(action, { form: { ...form, csrftoken }, maxRedirects: 0 });
  if (response.status() !== 302) {
    throw new Error(`POST ${action} answered ${response.status()}: ${(await response.text()).slice(0, 500)}`);
  }
}

export default async function globalSetup(config: FullConfig): Promise<void> {
  const baseURL = config.projects[0].use.baseURL;
  fs.mkdirSync("tmp/e2e", { recursive: true });

  const admin = await request.newContext({ baseURL });
  await submit(admin, "/sign-in", "/sign-in", { email: ADMIN_EMAIL, password: PASSWORD });
  await admin.storageState({ path: storageState("admin") });
  await admin.dispose();

  for (const [theme, email] of Object.entries(THEME_USERS) as [Theme, string][]) {
    const api = await request.newContext({ baseURL });
    await submit(api, "/sign-up", "/sign-up", { email, password: PASSWORD });
    if (theme !== "system") {
      await submit(api, "/settings", "/settings/theme", { theme });
    }
    await api.storageState({ path: storageState(theme) });
    await api.dispose();
  }
}
