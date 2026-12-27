import { expect, test, type Browser, type Page } from "@playwright/test";
import { api, PEOPLE, resetDatabase, testPassword, tokenFor } from "./local";

/**
 * Settings, Permissions (Phase 5 slice 5.1; foundation's screen on the shell route
 * /settings/permissions, reached from a "Permissions" link on Setup; overseer 2026-12-19).
 * 1. Dana (admin): Setup's Permissions link opens the screen; she sets Tech / stock to On, saves,
 *    sees "Saved.", and Tom (a tech) then gets true from foundation_caller_can('stock'), where he
 *    got false before.
 * 2. Priya (office): no Permissions link on Setup, and the address shows only the admin sentence.
 * 3. The menu follows 'billing': Tom with billing on sees Money and opens Invoices; Priya with
 *    billing off has no Money.
 * 4. Priya with billing off but quotes on still has Quotes in the menu (explore phase 5 #1).
 * Changes the database: resets before and after.
 */

const TOM = "tom.kowalczyk@grandriver.test";
const TOM_ID = "d1000000-0000-4000-8000-000000000005";
const PRIYA_ID = "d1000000-0000-4000-8000-000000000002";

test.beforeAll(() => resetDatabase());
test.afterAll(() => resetDatabase());

async function signedIn(browser: Browser, email: string): Promise<Page> {
  const ctx = await browser.newContext({ viewport: { width: 1280, height: 800 } });
  const page = await ctx.newPage();
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.getByTestId("screen-home").waitFor();
  return page;
}

/**
 * Sign in through the API. The reset in beforeAll restarts the API, so a connection Node kept open
 * from an earlier test file is closed ("fetch failed: other side closed", full run 2026-12-19):
 * retry once on that network error only; a refused sign-in still fails at once.
 */
async function tokenAfterReset(email: string): Promise<string> {
  try {
    return await tokenFor(email, testPassword());
  } catch (e) {
    if (!(e instanceof TypeError && e.message === "fetch failed")) throw e;
    return tokenFor(email, testPassword());
  }
}

/** foundation_caller_can(permission), asked as that person through the API. */
async function can(email: string, permission: string): Promise<unknown> {
  const token = await tokenAfterReset(email);
  const r = await api("/rest/v1/rpc/foundation_caller_can", { method: "POST", bearer: token, body: { permission } });
  expect(r.status, JSON.stringify(r.body)).toBe(200);
  return r.body;
}

test("Dana turns on stock for techs from Setup, Permissions; Tom then can", async ({ browser }) => {
  expect(await can(TOM, "stock"), "a tech has no stock by default").toBe(false);

  const page = await signedIn(browser, PEOPLE.dana.email);
  await page.goto("/setup");
  await page.getByTestId("screen-setup").waitFor();
  await page.getByTestId("setup-permissions-link").click();
  await expect(page).toHaveURL(/\/settings\/permissions$/);
  const screen = page.getByTestId("screen-role-permissions");
  await expect(screen.getByTestId("perm-stock")).toBeVisible();

  await page.locator("#perm-stock-tech").selectOption("on");
  await page.getByRole("button", { name: "Save permissions" }).click();
  await expect(screen).toContainText("Saved.");
  await expect(page.locator("#perm-stock-tech")).toHaveValue("on");

  expect(await can(TOM, "stock"), "Tom after the shop default is On").toBe(true);
  await page.context().close();
});

test("Priya (office) has no Permissions link and can't open the screen", async ({ browser }) => {
  const page = await signedIn(browser, PEOPLE.priya.email);
  await page.goto("/setup");
  await page.getByTestId("screen-setup").waitFor();
  await expect(page.getByTestId("setup-permissions-link")).toHaveCount(0);
  await page.goto("/settings/permissions");
  const screen = page.getByTestId("screen-role-permissions");
  await expect(screen).toContainText("Only an admin can change permissions. Ask your admin.");
  await expect(screen.getByRole("button", { name: "Save permissions" })).toHaveCount(0);
  await page.context().close();
});

/** Dana (admin) sets one person's switch, as foundation_set_person_permission does for the Permissions tab. */
async function setPersonSwitch(userId: string, permission: string, isOn: boolean): Promise<void> {
  const token = await tokenAfterReset(PEOPLE.dana.email);
  const r = await api("/rest/v1/rpc/foundation_set_person_permission", {
    method: "POST",
    bearer: token,
    body: { user_id: userId, permission, is_on: isOn },
  });
  expect(r.status, JSON.stringify(r.body)).toBeLessThan(300);
}

/** The words of the menu's links, as the person sees them. */
async function menuWords(page: Page): Promise<string[]> {
  const nav = page.getByRole("navigation", { name: "Menu" });
  await expect(nav.getByRole("link", { name: "Home", exact: true })).toBeVisible();
  return (await nav.getByRole("link").allInnerTexts()).map((t) => t.trim());
}

// The menu follows permissions (slice 5.1; foundation dc9718b, DECISIONS 2026-12-19): Money shows
// to whoever holds 'billing', whatever their role.
test("Tom (tech) switched on for billing sees Money and opens Invoices", async ({ browser }) => {
  const before = await signedIn(browser, TOM);
  expect(await menuWords(before), "a tech has no Money by default").not.toContain("Money");
  await before.context().close();

  await setPersonSwitch(TOM_ID, "billing", true);
  const page = await signedIn(browser, TOM);
  expect(await menuWords(page)).toContain("Money");
  await page.getByRole("navigation", { name: "Menu" }).getByRole("link", { name: "Money", exact: true }).click();
  await expect(page.getByTestId("screen-invoices")).toBeVisible();
  await expect(page.getByText("2325").first()).toBeVisible();
  await page.context().close();
});

test("Priya (office) switched off for billing doesn't see Money", async ({ browser }) => {
  const before = await signedIn(browser, PEOPLE.priya.email);
  expect(await menuWords(before), "the office has Money by default").toContain("Money");
  await before.context().close();

  await setPersonSwitch(PRIYA_ID, "billing", false);
  const page = await signedIn(browser, PEOPLE.priya.email);
  expect(await menuWords(page)).not.toContain("Money");
  await page.context().close();
});

// Explore phase 5 #1 (overseer 2026-12-27): with Make invoices ('billing') off and Quotes on, Priya
// may still work on quotes, so the menu keeps Quotes where it was, without Money. Runs after the
// test above, which turned her billing off; this sets it again so it stands alone.
test("Priya with billing off but quotes on keeps Quotes in the menu, and it opens", async ({ browser }) => {
  await setPersonSwitch(PRIYA_ID, "billing", false);
  const page = await signedIn(browser, PEOPLE.priya.email);
  const nav = page.getByRole("navigation", { name: "Menu" });
  await expect(nav.getByRole("link", { name: "Quotes", exact: true })).toBeVisible();
  const words = await menuWords(page);
  expect(words).not.toContain("Money");
  // Where Money -> Quotes would be: after Jobs, before People (the database's order).
  expect(words.indexOf("Quotes")).toBe(words.indexOf("Jobs") + 1);
  await nav.getByRole("link", { name: "Quotes", exact: true }).click();
  await expect(page).toHaveURL(/\/m\/money\/quotes$/);
  await expect(page.getByTestId("screen-quotes")).toBeVisible();
  await expect(nav.getByRole("link", { name: "Quotes", exact: true })).toHaveAttribute("aria-current", "page");
  await page.context().close();
});