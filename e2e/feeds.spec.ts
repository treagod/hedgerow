import fs from "node:fs";
import { expect, test, type Locator, type Page, type TestInfo } from "@playwright/test";
import { openDrawer, openFresh, watchErrors } from "./support/contexts";
import { FIXTURES, addFolder } from "./support/feeds";

// Feed management from 1.3 in the browser (ADR-0020): with JavaScript the forms open in dialogs,
// without it they are pages. Each test uses a fresh account.

const scripted = (testInfo: TestInfo) => testInfo.project.use.javaScriptEnabled !== false;
const drawer = (testInfo: TestInfo) => testInfo.project.use.viewport!.width < 1200;
// The test feeds name images on feeds.example, which does not exist: the image proxy answers those
// with an error, as it should. "https://feeds.example" in base64.
const MISSING_IMAGES = /aHR0cHM6Ly9mZWVkcy5leGFtcGxl/;

// Where the form is: the dialog with JavaScript, the page without.
function form(page: Page, testInfo: TestInfo): Page | Locator {
  return scripted(testInfo) ? page.getByRole("dialog") : page;
}

async function sidebarLink(page: Page, testInfo: TestInfo, name: string | RegExp): Promise<void> {
  if (drawer(testInfo)) await openDrawer(page);
  await page.locator("#sidebar").getByRole("link", { name }).click();
}

test("add a feed by its site's address, and choose between two discovered feeds", async ({ browser }, testInfo) => {
  const { context, page } = await openFresh(browser, testInfo, "add");
  const done = watchErrors(page, MISSING_IMAGES);
  const area = form(page, testInfo);
  await page.goto("/unread");

  // A web page, not a feed: discovery finds the one feed it links to and subscribes to it. (The
  // well-known paths of discovery/site/ only work at an origin's root: spec/apps/fetching.)
  await sidebarLink(page, testInfo, "Add a feed");
  await area.getByLabel("Website or feed address").fill(`${FIXTURES}/discovery/anchors.html`);
  await area.getByRole("button", { name: "Add feed" }).click();
  await expect(page).toHaveURL(/\/feeds\/\d+$/);
  await expect(page.getByRole("heading", { level: 1, name: "Hedgerow Test Feed" })).toBeVisible();
  const firstPath = new URL(page.url()).pathname;
  expect(await page.request.get(`${firstPath}/edit`).then((r) => r.text())).toContain(`${FIXTURES}/feeds/rss1.rdf`);

  // This page links two feeds: the form asks which one.
  await sidebarLink(page, testInfo, "Add a feed");
  await area.getByLabel("Website or feed address").fill(`${FIXTURES}/discovery/link.html`);
  await area.getByRole("button", { name: "Add feed" }).click();
  const choices = area.getByRole("group", { name: "This site has several feeds. Which one do you want?" });
  await expect(choices.getByRole("radio")).toHaveCount(2);
  await choices.getByRole("radio", { name: /\/feeds\/atom\.xml/ }).check();
  await area.getByRole("button", { name: "Subscribe" }).click();
  await expect(page).not.toHaveURL(new RegExp(`${firstPath}$`)); // the same title as the first feed
  await expect(page).toHaveURL(/\/feeds\/\d+$/);
  await expect(page.getByRole("heading", { level: 1, name: "Hedgerow Test Feed" })).toBeVisible();
  const second = await page.request.get(`${new URL(page.url()).pathname}/edit`).then((r) => r.text());
  expect(second).toContain(`${FIXTURES}/feeds/atom.xml`);
  done();
  await context.close();
});

test("rename a feed, move it to a folder, fetch it now and unsubscribe", async ({ browser }, testInfo) => {
  const { context, page } = await openFresh(browser, testInfo, "manage");
  const done = watchErrors(page);
  const area = form(page, testInfo);
  const folder = await addFolder(page, "Reading");
  await page.goto("/unread");
  await sidebarLink(page, testInfo, "Add a feed");
  // A feed URL of this test alone, so the fixture server's count for it is this test's fetches.
  const resource = `/feeds/shell.xml?run=${testInfo.project.name}-${Date.now()}`;
  const fetches = async () => Number(await (await page.request.get(`${FIXTURES}/requests?resource=${encodeURIComponent(resource)}`)).text());
  await area.getByLabel("Website or feed address").fill(`${FIXTURES}${resource}`);
  await area.getByRole("button", { name: "Add feed" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Field Notes" })).toBeVisible();
  const feedPath = new URL(page.url()).pathname;
  const actions = page.locator(".app-list-actions");

  await actions.getByRole("link", { name: "Feed settings" }).click();
  await area.getByLabel("Name", { exact: true }).fill("My notes");
  await area.getByLabel("Folder").selectOption({ label: "Reading" });
  await area.getByRole("button", { name: "Save" }).click();
  if (scripted(testInfo)) {
    await expect(page).toHaveURL(new RegExp(`${feedPath}$`)); // the dialog ends on the feed's list
    await expect(page.getByRole("heading", { level: 1, name: "My notes" })).toBeVisible();
  } else {
    await expect(page).toHaveURL(new RegExp(`${feedPath}/edit\\?saved=1$`));
    await expect(page.getByText("Saved.")).toBeVisible();
    await page.goto(feedPath);
    await expect(page.getByRole("heading", { level: 1, name: "My notes" })).toBeVisible();
  }
  // The feed is in the folder now: the folder's list has it, and the sidebar lists it there.
  await page.goto(`/folders/${folder}`);
  await expect(page.locator(".article-preview").first()).toContainText("My notes");
  if (drawer(testInfo)) await openDrawer(page);
  await expect(page.locator(".app-folder-feeds").getByRole("link", { name: /^My notes/ })).toBeAttached();

  // Fetch now: the answer says when, and the worker (inline, a round every 10 s) fetches the feed.
  await page.goto(feedPath);
  await actions.getByRole("link", { name: "Feed settings" }).click();
  const before = await fetches();
  expect(before).toBeGreaterThan(0); // fetched when it was added
  await area.getByRole("button", { name: "Fetch now" }).click();
  await expect(area.getByText("The feed is due now.")).toBeVisible();
  await expect.poll(fetches, { timeout: 25_000 }).toBeGreaterThan(before);

  // Unsubscribe: its own dialog (or page) asks first.
  await page.goto(feedPath);
  await actions.getByRole("link", { name: "Unsubscribe" }).click();
  await expect(area.getByRole("heading", { name: "Unsubscribe" })).toBeVisible();
  await area.getByRole("button", { name: "Yes, unsubscribe" }).click();
  await expect(page).toHaveURL(/\/unread$/);
  await expect(page.getByRole("heading", { name: "No feeds yet" })).toBeVisible();
  expect((await page.request.get(feedPath)).status()).toBe(404);
  done();
  await context.close();
});

test("import the fixture OPML file, and export a file that parses as OPML", async ({ browser }, testInfo) => {
  const { context, page } = await openFresh(browser, testInfo, "opml");
  const done = watchErrors(page);
  const area = form(page, testInfo);
  await page.goto("/unread");

  await sidebarLink(page, testInfo, "Import OPML");
  await area.getByLabel(/Drop an OPML file/).setInputFiles("spec/fixtures/opml/subscriptions.opml");
  if (!scripted(testInfo)) await area.getByRole("button", { name: "Import" }).click(); // with JS, choosing submits
  await expect(area.getByText("Imported feeds: 2")).toBeVisible();
  await expect(area.getByText("Skipped (already subscribed, invalid or over the limit): 0")).toBeVisible();
  await area.getByRole("link", { name: "Go to your articles" }).click();
  await expect(page).toHaveURL(/\/unread$/);
  if (drawer(testInfo)) await openDrawer(page);
  const sidebar = page.locator("#sidebar");
  await expect(sidebar.getByRole("link", { name: /^Morning reads/ })).toBeAttached();
  await expect(sidebar.locator(".app-folder-feeds").getByRole("link", { name: /^Field Notes/ })).toBeAttached();

  // Export from Settings: a download, which parses as OPML with both feeds and the folder.
  await page.goto("/settings");
  const download = page.waitForEvent("download");
  await page.getByRole("link", { name: "Export OPML" }).click();
  const file = await (await download).path();
  const opml = await page.evaluate((text) => {
    const doc = new DOMParser().parseFromString(text, "application/xml");
    if (doc.querySelector("parsererror")) return null;
    return {
      root: doc.documentElement.nodeName,
      folders: [...doc.querySelectorAll("body > outline:not([xmlUrl])")].map((o) => o.getAttribute("text")),
      feeds: [...doc.querySelectorAll("outline[xmlUrl]")].map((o) => o.getAttribute("xmlUrl")).sort(),
    };
  }, fs.readFileSync(file, "utf8"));
  expect(opml).toEqual({
    root: "opml",
    folders: ["Morning reads"],
    feeds: [`${FIXTURES}/feeds/many.xml?opml=1`, `${FIXTURES}/feeds/shell.xml?opml=1`],
  });
  done();
  await context.close();
});
