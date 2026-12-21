import { expect, test, type Page } from "@playwright/test";
// Placed here by shell from modules/jobs/tests/e2e (slice 5.3); the import is "./local" here.
import { api, resetDatabase, testPassword, tokenFor } from "./local";

/**
 * Slice 5.3 (Derek approved 2026-12-20): the tablet per work order.
 * Priya adds work order 2 "Rig and move" to one of Tom's scheduled jobs: Aaron supervises, Jordan
 * is on the crew. Jordan's My jobs lists it as "Crew" with no Take out. Aaron's lists it as
 * "Supervisor"; he takes it out, the screen names the crew, the Time tab has a row per person, and
 * the check-in saves each person's time on work order 2. With "Time per person" off the tablet asks
 * for one total, saved under the supervisor. With work orders off, My jobs is the jobs list again.
 * Changes the database: resets before and after.
 */

const TOM = { email: "tom.kowalczyk@grandriver.test", id: "d1000000-0000-4000-8000-000000000005" };
const AARON = { email: "aaron.little@grandriver.test", id: "d1000000-0000-4000-8000-000000000006" };
const JORDAN = { email: "jordan.price@grandriver.test", id: "d1000000-0000-4000-8000-000000000008" };
const PRIYA = "priya.raman@grandriver.test";
const DANA = "dana.whitfield@grandriver.test";

test.beforeAll(() => resetDatabase());
test.afterAll(() => resetDatabase());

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

async function signOut(page: Page) {
  await page.context().clearCookies();
  await page.evaluate(() => window.localStorage.clear());
}

async function shot(page: Page, name: string) {
  if (process.env.HBS_SHOTS) await page.screenshot({ path: `${process.env.HBS_SHOTS}/${name}.png`, fullPage: true });
}

/** My jobs' scheduled rows (table) or cards (narrow), whichever shows. */
const shown = (page: Page) => page.locator('[data-testid="scheduled-job-row"]:visible, [data-testid="scheduled-job-card"]:visible');

const today = () => new Date().toLocaleDateString("en-CA", { timeZone: "America/Toronto" });

/** A new work order on Tom's first scheduled job, today, with Aaron supervising and Jordan on the crew. */
async function workOrder(priya: string, title: string): Promise<{ wo: string; jobNumber: number }> {
  const rows = await api(`/rest/v1/scheduling_assignment_v1?user_id=eq.${TOM.id}&job_status=eq.scheduled&select=job_id,job_number&order=job_number`, { bearer: priya });
  const job = (rows.body as { job_id: string; job_number: number }[])[0];
  expect(job, JSON.stringify(rows.body)).toBeTruthy();
  const wo = (await rpc(priya, "jobs_save_work_order", {
    work_order_id: null, job_id: job.job_id, title, work_on: today(), start_time: null,
    expected_minutes: null, notes: null, kind_ids: [],
  })) as string;
  await rpc(priya, "scheduling_set_supervisor", { work_order_id: wo, user_id: AARON.id });
  await rpc(priya, "scheduling_add_crew", { work_order_id: wo, user_id: JORDAN.id });
  return { wo, jobNumber: job.job_number };
}

/** The time saved on a work order, once the tablet's check-in has landed. */
async function timeOn(priya: string, wo: string): Promise<{ user_id: string; minutes: number }[]> {
  const r = await api(`/rest/v1/jobs_field_work_v1?kind=eq.time&work_order_id=eq.${wo}&select=user_id,minutes&order=minutes`, { bearer: priya });
  return r.body as { user_id: string; minutes: number }[];
}

test("slice 5.3 tablet: My jobs per work order, the work order screen, time per person", async ({ page }) => {
  const priya = await token(PRIYA);
  const { wo, jobNumber } = await workOrder(priya, "Rig and move");
  const line = `Job ${jobNumber} · WO 2 Rig and move`;

  // Jordan is on the crew: the row says so, and only the supervisor takes it out.
  await signIn(page, JORDAN.email);
  await page.goto("/m/jobs/tablet");
  const jordanCard = shown(page).filter({ hasText: line });
  await expect(jordanCard).toContainText(`${line} · Crew`, { timeout: 15_000 });
  await expect(jordanCard.getByRole("button", { name: "Take out" })).toHaveCount(0);
  await signOut(page);

  // Aaron supervises: he takes it out.
  await signIn(page, AARON.email);
  await page.goto("/m/jobs/tablet");
  const card = shown(page).filter({ hasText: line });
  await expect(card).toContainText(`${line} · Supervisor`, { timeout: 15_000 });
  await shot(page, "tablet-my-work");
  await card.getByRole("button", { name: "Take out" }).click();
  await page.getByTestId("screen-tablet-job").waitFor();
  await expect(page.getByRole("heading", { name: `Job ${jobNumber}, work order 2` })).toBeVisible();
  await expect(page.getByTestId("screen-tablet-job")).toContainText("Jordan Price");

  // Time per person (on by default): a row for Aaron and a row for Jordan.
  await page.getByRole("tab", { name: "Time" }).click();
  await expect(page.getByTestId("tablet-time-person")).toHaveCount(2);
  await page.getByLabel("Aaron Little hours", { exact: true }).fill("1");
  await page.getByLabel("Aaron Little minutes", { exact: true }).fill("30");
  await page.getByLabel("Jordan Price minutes", { exact: true }).fill("30");
  await page.getByRole("button", { name: "Add time" }).click();
  await expect(page.getByTestId("tablet-time")).toHaveCount(2);
  await expect(page.getByTestId("tablet-time").filter({ hasText: "Aaron Little: 1 h 30 min" })).toHaveCount(1);
  await expect(page.getByTestId("tablet-time").filter({ hasText: "Jordan Price: 30 min" })).toHaveCount(1);
  await expect(page.getByTestId("tablet-time-total")).toHaveText("Total: 2 h");
  await shot(page, "tablet-work-order-time");

  await page.getByRole("button", { name: "Finish work order" }).click();
  await expect(page.getByRole("dialog")).toContainText(`Finish work order 2 of job ${jobNumber}?`);
  await page.getByRole("dialog").getByRole("button", { name: "Finish work order" }).click();
  await expect.poll(() => timeOn(priya, wo), { timeout: 30_000 }).toEqual([
    { user_id: JORDAN.id, minutes: 30 },
    { user_id: AARON.id, minutes: 90 },
  ]);
  const status = await api(`/rest/v1/work_order_v1?id=eq.${wo}&select=status`, { bearer: priya });
  expect(status.body).toEqual([{ status: "done" }]);

  // "Time per person" off: one total, saved under the supervisor.
  await rpc(await token(DANA), "jobs_set_time_per_person_on", { is_on: false });
  const second = await workOrder(priya, "Set and level");
  await page.goto("/m/jobs/tablet");
  const card3 = shown(page).filter({ hasText: `Job ${second.jobNumber} · WO 3 Set and level` });
  await card3.getByRole("button", { name: "Take out" }).click({ timeout: 15_000 });
  await page.getByTestId("screen-tablet-job").waitFor();
  await page.getByRole("tab", { name: "Time" }).click();
  await expect(page.getByTestId("tablet-time-person")).toHaveCount(1);
  await page.getByLabel("Hours", { exact: true }).fill("2");
  await page.getByRole("button", { name: "Add time" }).click();
  await expect(page.getByTestId("tablet-time")).toHaveText(/^2 h on /);
  await page.getByRole("button", { name: "Finish work order" }).click();
  await page.getByRole("dialog").getByRole("button", { name: "Finish work order" }).click();
  await expect.poll(() => timeOn(priya, second.wo), { timeout: 30_000 }).toEqual([{ user_id: AARON.id, minutes: 120 }]);
  await signOut(page);

  // Work orders off: Tom's My jobs is the jobs list again, Take out on the job.
  await rpc(await token(DANA), "jobs_set_work_orders_on", { is_on: false });
  await signIn(page, TOM.email);
  await page.goto("/m/jobs/tablet");
  const tom = shown(page).first();
  await expect(tom).toContainText("Job ", { timeout: 15_000 });
  await expect(shown(page).filter({ hasText: " · WO " })).toHaveCount(0);
  await expect(tom.getByRole("button", { name: "Take out" })).toBeVisible();
});
