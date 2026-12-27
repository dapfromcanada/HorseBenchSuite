import { expect, test, type Page } from "@playwright/test";
// Placed here by shell from modules/jobs/tests/e2e (jobs e494925, explore phase 5 #2, #10); the import is "./local" here.
import { api, resetDatabase, testPassword, tokenFor } from "./local";

/**
 * Phase 5 exploratory pass (2026-12-27), jobs' screen items (words approved by the overseer):
 * - #2: Dana turns Priya's "Make invoices" ('billing') off: a done job's page shows no Invoice fact
 *   (it showed one with an empty value). Switched back on, it shows again.
 * - #10: Tom's scheduled job gets work order 2 (Aaron supervises). Tom takes out work order 1: the
 *   screen says "Job N, work order 1", "Finish work order", "Finish work order 1 of job N?", and once
 *   checked in "Work order 1 is checked in. 1 more on this job." (it said "Finish job N?" and "Job N
 *   was checked in.").
 * Changes the database: resets before and after.
 */

const TOM = { email: "tom.kowalczyk@grandriver.test", id: "d1000000-0000-4000-8000-000000000005" };
const AARON = { id: "d1000000-0000-4000-8000-000000000006" };
const PRIYA = { email: "priya.raman@grandriver.test", id: "d1000000-0000-4000-8000-000000000002" };
const DANA = "dana.whitfield@grandriver.test";

test.beforeAll(async () => {
  test.setTimeout(180_000);
  await resetDatabase();
});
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

async function rpc(bearer: string, name: string, body: Record<string, unknown>) {
  const r = await api(`/rest/v1/rpc/${name}`, { method: "POST", bearer, body });
  expect(r.status, `${name}: ${JSON.stringify(r.body)}`).toBeLessThan(300);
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

const today = () => new Date().toLocaleDateString("en-CA", { timeZone: "America/Toronto" });

/** My jobs' scheduled rows (table) or cards (narrow), whichever shows. */
const shown = (page: Page) => page.locator('[data-testid="scheduled-job-row"]:visible, [data-testid="scheduled-job-card"]:visible');

test("explore #2: without Make invoices the Job page has no Invoice fact", async ({ page }) => {
  const priya = await token(PRIYA.email);
  const done = await api("/rest/v1/jobs?status=eq.done&select=id,number&order=number&limit=1", { bearer: priya });
  const job = (done.body as { id: string; number: number }[])[0];
  expect(job, JSON.stringify(done.body)).toBeTruthy();
  const facts = page.getByTestId("detail-facts");
  const invoice = facts.locator("dt", { hasText: /^Invoice$/ });

  await signIn(page, PRIYA.email);
  await page.goto(`/m/jobs/job/${job.id}`);
  await expect(invoice).toHaveCount(1, { timeout: 15_000 });

  await rpc(await token(DANA), "foundation_set_person_permission", { user_id: PRIYA.id, permission: "billing", is_on: false });
  await page.reload();
  await expect(facts.locator("dt", { hasText: /^Customer$/ })).toBeVisible({ timeout: 15_000 });
  await expect(invoice).toHaveCount(0);
  await shot(page, "explore-p5-no-invoice-fact");
});

test("explore #10: the tablet names work order 1 of a job with two work orders", async ({ browser }) => {
  const priya = await token(PRIYA.email);
  const rows = await api(`/rest/v1/scheduling_assignment_v1?user_id=eq.${TOM.id}&job_status=eq.scheduled&select=job_id,job_number&order=job_number`, { bearer: priya });
  const job = (rows.body as { job_id: string; job_number: number }[])[0];
  expect(job, JSON.stringify(rows.body)).toBeTruthy();
  const wo2 = (await rpc(priya, "jobs_save_work_order", {
    work_order_id: null, job_id: job.job_id, title: "Rig and move", work_on: today(), start_time: null,
    expected_minutes: null, notes: null, kind_ids: [],
  })) as string;
  await rpc(priya, "scheduling_set_supervisor", { work_order_id: wo2, user_id: AARON.id });

  const ctx = await browser.newContext({ viewport: { width: 820, height: 1180 }, hasTouch: true, isMobile: true });
  const page = await ctx.newPage();
  await signIn(page, TOM.email);
  await page.goto("/m/jobs/tablet");
  const card = shown(page).filter({ hasText: `Job ${job.job_number} · WO 1` });
  await card.getByRole("button", { name: "Take out" }).click({ timeout: 15_000 });
  await page.getByTestId("screen-tablet-job").waitFor();
  const jobUrl = page.url();
  await expect(page.getByRole("heading", { name: `Job ${job.job_number}, work order 1` })).toBeVisible();

  await page.getByRole("button", { name: "Finish work order" }).click();
  await expect(page.getByRole("dialog")).toContainText(`Finish work order 1 of job ${job.job_number}?`);
  await page.getByRole("dialog").getByRole("button", { name: "Finish work order" }).click();
  await expect(page.getByTestId("offline-banner")).toHaveText("Online · All synced", { timeout: 20_000 });
  await page.goto(jobUrl);
  await expect(page.getByRole("status").filter({ hasText: /^Work order 1/ })).toHaveText(/^Work order 1 is checked in\. 1 more on this job\./, {
    timeout: 15_000,
  });
  await shot(page, "explore-p5-work-order-checked-in");
  await ctx.close();
});
