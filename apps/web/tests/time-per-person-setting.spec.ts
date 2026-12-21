import { expect, test, type Page } from "@playwright/test";
import { api, PEOPLE, resetDatabase, testPassword, tokenFor } from "./local";

/**
 * Settings, Work orders, "Time per person" (Phase 5 slice 5.3, Derek approved 2026-12-20): on by
 * default, changed only by an admin, beside "Use work orders".
 * - Dana (admin) turns it off: "Saved.", the database says off and Work orders stays on. She turns
 *   it on again.
 * - Priya (office) gets the admin-only sentence; the database refuses her with jobs' sentence.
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

async function isOn(name: "jobs_time_per_person_on" | "jobs_work_orders_on"): Promise<boolean> {
  const r = await api(`/rest/v1/rpc/${name}`, { method: "POST", bearer: await tokenFor(PEOPLE.dana.email, testPassword()), body: {} });
  expect(r.status, JSON.stringify(r.body)).toBeLessThan(300);
  return r.body as boolean;
}

async function setAndSave(page: Page, on: boolean) {
  await page.goto("/setup");
  await page.getByTestId("setup-work-orders-link").click();
  const box = page.getByLabel("Time per person");
  await expect(box).toBeVisible({ timeout: 15_000 });
  await expect(box).toBeChecked({ checked: !on });
  await box.setChecked(on);
  await page.getByRole("button", { name: "Save", exact: true }).click();
  await expect(page.getByTestId("screen-work-orders-setting").getByRole("status")).toHaveText("Saved.");
}

test("slice 5.3: Dana turns Time per person off and on again", async ({ page }) => {
  expect(await isOn("jobs_time_per_person_on")).toBe(true);
  await signIn(page, PEOPLE.dana.email);

  await setAndSave(page, false);
  expect(await isOn("jobs_time_per_person_on")).toBe(false);
  expect(await isOn("jobs_work_orders_on")).toBe(true);

  await setAndSave(page, true);
  expect(await isOn("jobs_time_per_person_on")).toBe(true);
});

test("slice 5.3: Priya (office) can't change Time per person", async ({ page }) => {
  await signIn(page, PEOPLE.priya.email);
  await page.goto("/settings/work-orders");
  await expect(page.getByTestId("screen-work-orders-setting")).toContainText("Only an admin can change the work orders setting. Ask your admin.");
  await expect(page.getByLabel("Time per person")).toHaveCount(0);

  const r = await api("/rest/v1/rpc/jobs_set_time_per_person_on", {
    method: "POST",
    bearer: await tokenFor(PEOPLE.priya.email, testPassword()),
    body: { is_on: false },
  });
  expect(r.status).toBeGreaterThanOrEqual(400);
  expect(JSON.stringify(r.body)).toContain("You can't change the time per person setting. Only an admin can.");
  expect(await isOn("jobs_time_per_person_on")).toBe(true);
});
