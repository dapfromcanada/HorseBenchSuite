import { expect, test, type Page } from "@playwright/test";
import { api, PEOPLE, resetDatabase, testPassword, tokenFor } from "./local";

/**
 * Settings, Work orders (Phase 5 slice 5.2; jobs' request 2026-12-20): the shop's "Work orders"
 * setting, on by default, changed only by an admin.
 * - Dana (admin) turns it off from Setup: "Saved.", the database says off, and the Job page has no
 *   Work orders tab. She turns it on again: the tab is back.
 * - Priya (office) gets the admin-only sentence and no Save button; the database refuses her too.
 * Changes the database: resets before and after.
 */

test.beforeAll(() => resetDatabase());
test.afterAll(() => resetDatabase());

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.getByTestId("screen-home").waitFor();
}

async function workOrdersOn(email: string): Promise<boolean> {
  const r = await api("/rest/v1/rpc/jobs_work_orders_on", { method: "POST", bearer: await tokenFor(email, testPassword()), body: {} });
  expect(r.status, JSON.stringify(r.body)).toBeLessThan(300);
  return r.body as boolean;
}

async function setAndSave(page: Page, on: boolean) {
  await page.goto("/setup");
  await page.getByTestId("setup-work-orders-link").click();
  const box = page.getByLabel("Use work orders");
  await expect(box).toBeVisible({ timeout: 15_000 });
  await box.setChecked(on);
  await page.getByRole("button", { name: "Save", exact: true }).click();
  await expect(page.getByTestId("screen-work-orders-setting").getByRole("status")).toHaveText("Saved.");
}

async function jobTabs(page: Page) {
  await page.goto("/m/jobs");
  await page.getByLabel("Search by job number, customer or machine").fill("1353");
  await page.getByRole("link", { name: "Job 1353" }).first().click();
  await expect(page.getByRole("tab", { name: "Details" })).toBeVisible({ timeout: 15_000 });
  return page.getByRole("tab", { name: "Work orders" });
}

test("slice 5.2: Dana turns Work orders off and on again in Settings", async ({ page }) => {
  expect(await workOrdersOn(PEOPLE.dana.email)).toBe(true);
  await signIn(page, PEOPLE.dana.email);

  await setAndSave(page, false);
  expect(await workOrdersOn(PEOPLE.dana.email)).toBe(false);
  await expect(await jobTabs(page)).toHaveCount(0);

  await setAndSave(page, true);
  expect(await workOrdersOn(PEOPLE.dana.email)).toBe(true);
  await expect(await jobTabs(page)).toHaveCount(1);
});

test("slice 5.2: Priya (office) can't change the Work orders setting", async ({ page }) => {
  await signIn(page, PEOPLE.priya.email);
  await page.goto("/settings/work-orders");
  const screen = page.getByTestId("screen-work-orders-setting");
  await expect(screen).toContainText("Only an admin can change the work orders setting. Ask your admin.");
  await expect(page.getByRole("button", { name: "Save", exact: true })).toHaveCount(0);

  const r = await api("/rest/v1/rpc/jobs_set_work_orders_on", {
    method: "POST",
    bearer: await tokenFor(PEOPLE.priya.email, testPassword()),
    body: { is_on: false },
  });
  expect(r.status).toBeGreaterThanOrEqual(400);
  expect(JSON.stringify(r.body)).toContain("You can't change the work orders setting. Only an admin can.");
  expect(await workOrdersOn(PEOPLE.dana.email)).toBe(true);
});
