import { expect, test, type Page } from "@playwright/test";
import { api, resetDatabase, testPassword, tokenFor } from "./local";

/**
 * Phase 5 slice 5.2 step 1 (Derek approved 2026-12-20): work orders on the Job page.
 * - Setting on (the default): job 1353 has a "Work orders" tab with work order 1 (Inspection,
 *   Aaron Little as supervisor). Priya (office) adds "Rig and move" needing Forklift, opens it,
 *   marks it done; work order 1 is then the last open one, and its own Mark done is refused with
 *   the database's words (the job's Mark done finishes it).
 * - Tom (tech, no 'jobs'): reads the tab, no Add work order, no buttons on a work order.
 * - Setting off (Dana, admin): no Work orders tab; the Job page is as before.
 * Placed by shell from modules/jobs/tests/e2e/jobs-work-orders.spec.ts (runs in the "field" project).
 * Seed fact: job 1353 (Inspection) is scheduled for Aaron Little. Changes the database: resets
 * before and after.
 */

const PRIYA = "priya.raman@grandriver.test";
const TOM = "tom.kowalczyk@grandriver.test";
const DANA = "dana.whitfield@grandriver.test";

test.beforeAll(() => resetDatabase());
test.afterAll(() => resetDatabase());

/** The reset restarts the API: retry once on a dropped connection only. */
async function token(email: string): Promise<string> {
  try {
    return await tokenFor(email, testPassword());
  } catch (e) {
    if (!(e instanceof TypeError && e.message === "fetch failed")) throw e;
    return tokenFor(email, testPassword());
  }
}

async function setWorkOrders(isOn: boolean) {
  const r = await api("/rest/v1/rpc/jobs_set_work_orders_on", { method: "POST", bearer: await token(DANA), body: { is_on: isOn } });
  expect(r.status, JSON.stringify(r.body)).toBeLessThan(300);
}

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));
}

async function shot(page: Page, name: string) {
  if (process.env.HBS_SHOTS) await page.screenshot({ path: `${process.env.HBS_SHOTS}/${name}.png`, fullPage: true });
}

async function openJob(page: Page, n: number) {
  await page.goto("/m/jobs");
  await page.getByLabel("Search by job number, customer or machine").fill(String(n));
  await page.getByRole("link", { name: `Job ${n}` }).first().click();
  await expect(page.getByTestId("job-assigned")).toBeVisible({ timeout: 15_000 });
}

const workOrdersTab = (page: Page) => page.getByRole("tab", { name: "Work orders" });

test("slice 5.2: Priya adds a work order, marks it done; the last open one goes with the job", async ({ page }) => {
  await signIn(page, PRIYA);
  await openJob(page, 1353);
  await workOrdersTab(page).click();
  const rows = page.getByTestId("work-order-row");
  await expect(rows).toHaveCount(1);
  await expect(rows.first()).toContainText("Inspection");
  await expect(rows.first()).toContainText("Aaron Little");
  await expect(rows.first()).toContainText("Scheduled");
  await shot(page, "wo-job-1353-tab");

  await page.getByRole("button", { name: "Add work order" }).click();
  await expect(page.getByTestId("screen-work-order-form")).toBeVisible({ timeout: 15_000 });
  await page.getByLabel("Title").fill("Rig and move");
  await page.getByLabel("Forklift").check();
  await page.getByLabel("Notes (optional)").fill("Crane booked");
  await shot(page, "wo-add-form");
  await page.getByRole("button", { name: "Save work order" }).click();

  await expect(page.getByTestId("screen-job")).toBeVisible({ timeout: 15_000 });
  await workOrdersTab(page).click();
  await expect(rows).toHaveCount(2);
  await expect(rows.nth(1)).toContainText("Rig and move");
  await expect(rows.nth(1)).toContainText("Open");
  await page.getByRole("link", { name: "Rig and move" }).click();

  const wo = page.getByTestId("screen-work-order");
  await expect(wo.getByRole("heading", { name: "Job 1353, work order 2" })).toBeVisible({ timeout: 15_000 });
  await expect(page.getByTestId("detail-facts")).toContainText("Forklift");
  await expect(page.getByTestId("work-order-notes")).toHaveText("Crane booked");
  await shot(page, "wo-1353-2");
  await wo.getByRole("button", { name: "Mark done", exact: true }).click();
  await page.getByRole("dialog").getByRole("button", { name: "Mark done" }).click();
  await expect(wo.getByText("Done", { exact: true })).toBeVisible({ timeout: 15_000 });
  await expect(wo.getByRole("button", { name: "Edit work order" })).toHaveCount(0);

  // Work order 1 is now the job's last open one: the database refuses, in its own words.
  await page.goto(page.url().replace(/\/work-orders\/2$/, "/work-orders/1"));
  await expect(wo.getByRole("heading", { name: "Job 1353, work order 1" })).toBeVisible({ timeout: 15_000 });
  await wo.getByRole("button", { name: "Mark done", exact: true }).click();
  await page.getByRole("dialog").getByRole("button", { name: "Mark done" }).click();
  await expect(page.getByRole("dialog")).toContainText("This is the job's last open work order. Use Mark done on the job.");
  await shot(page, "wo-last-open-refused");
});

test("slice 5.2: Tom (no 'jobs') reads the work orders but can't change them", async ({ page }) => {
  await signIn(page, TOM);
  await openJob(page, 1353);
  await workOrdersTab(page).click();
  await expect(page.getByTestId("work-order-row").first()).toBeVisible();
  await expect(page.getByRole("button", { name: "Add work order" })).toHaveCount(0);
  await page.getByRole("link", { name: "Inspection" }).click();
  const wo = page.getByTestId("screen-work-order");
  await expect(wo.getByRole("heading", { name: "Job 1353, work order 1" })).toBeVisible({ timeout: 15_000 });
  for (const name of ["Mark done", "Edit work order", "Cancel work order"]) {
    await expect(wo.getByRole("button", { name, exact: true })).toHaveCount(0);
  }
});

test("slice 5.2: with Work orders off, the Job page is as before", async ({ page }) => {
  await setWorkOrders(false);
  try {
    await signIn(page, PRIYA);
    await openJob(page, 1353);
    await expect(page.getByRole("tab", { name: "Details" })).toBeVisible();
    await expect(workOrdersTab(page)).toHaveCount(0);
    await shot(page, "wo-off-job-1353");
  } finally {
    await setWorkOrders(true);
  }
});
