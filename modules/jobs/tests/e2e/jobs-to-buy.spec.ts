import { expect, test, type Page } from "@playwright/test";
// In apps/web/tests this is "./local".
import { api, PEOPLE, resetDatabase, testPassword, tokenFor } from "../../../../apps/web/tests/local";

/**
 * Phase 5 slice 5.7 (Derek approved 2026-12-23): inventory's "To buy" tab on jobs' pages, and the
 * to_buy warning. Setup (API): Priya asks for "Shims, 1 pack" on work order 1 of one of Marcus's
 * scheduled jobs.
 * - Priya (office): the Work order page has the "To buy" tab and the yellow box says "1 thing still
 *   to buy: Shims (requested)."
 * - Work orders off (Dana): the Job page has the "To buy" tab (work order 1's list) and the warning.
 * - Olive (Other Shop, inventory add-on off): her work order page has no "To buy" tab.
 * Changes the database: resets before and after.
 */

const MARCUS_ID = "d1000000-0000-4000-8000-000000000003";
const PRIYA = "priya.raman@grandriver.test";
const DANA = "dana.whitfield@grandriver.test";
const WARNING = "1 thing still to buy: Shims (requested).";

let jobId = "";

/** The reset restarts the API: retry once on a dropped connection only. */
async function token(email: string): Promise<string> {
  try {
    return await tokenFor(email, testPassword());
  } catch (e) {
    if (!(e instanceof TypeError && e.message === "fetch failed")) throw e;
    return tokenFor(email, testPassword());
  }
}

async function call(bearer: string, path: string, method: string, body?: unknown): Promise<unknown> {
  const r = await api(path, { method, bearer, body });
  expect(r.status, `${method} ${path}: ${JSON.stringify(r.body)}`).toBeLessThan(300);
  return r.body;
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

const tab = (page: Page, name: string) => page.getByRole("tab", { name, exact: true });

test.beforeAll(async () => {
  test.setTimeout(180_000);
  await resetDatabase();
  const priya = await token(PRIYA);
  const jobs = (await call(
    priya,
    `/rest/v1/scheduling_assignment_v1?user_id=eq.${MARCUS_ID}&job_status=eq.scheduled&select=job_id&order=job_number`,
    "GET",
  )) as { job_id: string }[];
  expect(jobs.length, "Marcus has a scheduled job").toBeGreaterThan(0);
  jobId = jobs[0].job_id;
  const wo = (await call(priya, `/rest/v1/work_order_v1?job_id=eq.${jobId}&number=eq.1&select=id`, "GET")) as { id: string }[];
  await call(priya, "/rest/v1/rpc/inventory_buy_request", "POST", {
    work_order_id: wo[0].id, item_id: null, description: "Shims", qty: 1, unit: "pack", needed_by: null, note: null,
  });
});
test.afterAll(async () => {
  test.setTimeout(180_000);
  await resetDatabase();
});

test("the Work order page has the To buy tab, and the warning shows", async ({ page }) => {
  await signIn(page, PRIYA);
  await page.goto(`/m/jobs/job/${jobId}/work-orders/1`);
  await expect(page.getByTestId("work-order-warnings")).toContainText(WARNING, { timeout: 15_000 });
  await expect(tab(page, "To buy")).toBeVisible();
  await shot(page, "to-buy-work-order-warning");
  await tab(page, "To buy").click();
  await expect(page.getByText("Shims").first()).toBeVisible({ timeout: 15_000 });
  await shot(page, "to-buy-work-order-tab");
});

test("work orders off: the Job page has the To buy tab and the warning", async ({ page }) => {
  await call(await token(DANA), "/rest/v1/rpc/jobs_set_work_orders_on", "POST", { is_on: false });
  try {
    await signIn(page, PRIYA);
    await page.goto(`/m/jobs/job/${jobId}`);
    await expect(page.getByTestId("job-to-buy-warnings")).toContainText(WARNING, { timeout: 15_000 });
    await expect(tab(page, "Work orders")).toHaveCount(0);
    await expect(tab(page, "To buy")).toBeVisible();
    await shot(page, "to-buy-job-page");
    await tab(page, "To buy").click();
    await expect(page.getByText("Shims").first()).toBeVisible({ timeout: 15_000 });
  } finally {
    await call(await token(DANA), "/rest/v1/rpc/jobs_set_work_orders_on", "POST", { is_on: true });
  }
});

test("inventory add-on off (Other Shop): no To buy tab", async ({ page }) => {
  const olive = await token(PEOPLE.olive.email);
  const theirs = (await call(olive, "/rest/v1/work_order_v1?number=eq.1&select=job_id&limit=1", "GET")) as { job_id: string }[];
  expect(theirs.length, "Other Shop has a work order").toBe(1);
  await signIn(page, PEOPLE.olive.email);
  await page.goto(`/m/jobs/job/${theirs[0].job_id}/work-orders/1`);
  await expect(tab(page, "Details")).toBeVisible({ timeout: 15_000 });
  await expect(tab(page, "To buy")).toHaveCount(0);
  await expect(tab(page, "Parts")).toHaveCount(0);
});
