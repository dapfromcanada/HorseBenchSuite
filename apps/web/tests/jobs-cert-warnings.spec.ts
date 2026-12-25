import { expect, test, type Page } from "@playwright/test";
// Placed here by shell from modules/jobs/tests/e2e (slice 5.2); the import is "./local" here.
import { api, resetDatabase, testPassword, tokenFor } from "./local";

/**
 * Slice 5.2 (Derek 2026-12-19: certifications warn, never block). Tom's Lockout/tagout lapses
 * yesterday (Dana changes it); Tom marks one of his scheduled jobs that needs it done today: the
 * database allows it and saves the warning, and the Job page shows it in the yellow box.
 * Changes the database: resets before and after.
 */

const TOM = { email: "tom.kowalczyk@grandriver.test", id: "d1000000-0000-4000-8000-000000000005" };
const PRIYA = "priya.raman@grandriver.test";
const DANA = "dana.whitfield@grandriver.test";
const NEEDS_LOCKOUT = ["Bearing replacement", "Conveyor belt replacement", "Hydraulic pump rebuild"];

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

test("slice 5.2: Mark done with a lapsed certification is allowed, and the Job page shows the warning", async ({ page }) => {
  const dana = await token(DANA);
  const kinds = await api(`/rest/v1/people_certification_kind_v1?name=eq.${encodeURIComponent("Lockout/tagout")}&select=id`, { bearer: dana });
  const kindId = (kinds.body as { id: string }[])[0]?.id;
  expect(kindId, JSON.stringify(kinds.body)).toBeTruthy();

  // One of Tom's scheduled jobs that needs Lockout/tagout, moved to today by Priya.
  const today = new Date().toLocaleDateString("en-CA", { timeZone: "America/Toronto" });
  const rows = await api(`/rest/v1/scheduling_assignment_v1?user_id=eq.${TOM.id}&job_status=eq.scheduled&select=job_id,job_number,job_type_name,work_on`, { bearer: dana });
  const job = (rows.body as { job_id: string; job_number: number; job_type_name: string; work_on: string }[])
    .filter((r) => NEEDS_LOCKOUT.includes(r.job_type_name))
    .sort((a, b) => a.job_number - b.job_number)[0];
  expect(job, JSON.stringify(rows.body)).toBeTruthy();
  const move = await api("/rest/v1/rpc/scheduling_assign", {
    method: "POST",
    bearer: await token(PRIYA),
    body: { job_id: job.job_id, user_id: TOM.id, work_on: today, start_time: null, expected_minutes: null },
  });
  expect(move.status, JSON.stringify(move.body)).toBeLessThan(300);

  // Dana: Tom's Lockout/tagout ended yesterday.
  const yesterday = new Date(Date.parse(`${today}T12:00:00Z`) - 86_400_000).toISOString().slice(0, 10);
  const lapse = await api(`/rest/v1/person_certifications?user_id=eq.${TOM.id}&kind_id=eq.${kindId}`, {
    method: "PATCH",
    bearer: dana,
    body: { expires_on: yesterday },
  });
  expect(lapse.status, JSON.stringify(lapse.body)).toBeLessThan(300);

  // Tom marks it done today: allowed (it was refused before slice 5.2).
  const done = await api("/rest/v1/rpc/jobs_mark_done", {
    method: "POST",
    bearer: await token(TOM.email),
    body: { job_id: job.job_id, done_on: today, labour_minutes: 60, note: null },
  });
  expect(done.status, JSON.stringify(done.body)).toBeLessThan(300);

  await signIn(page, PRIYA);
  await page.goto("/m/jobs");
  await page.getByLabel("Search by job number, customer or machine").fill(String(job.job_number));
  await page.getByRole("link", { name: `Job ${job.job_number}` }).first().click();
  await expect(page.getByTestId("job-done")).toBeVisible({ timeout: 15_000 });
  await expect(page.getByTestId("job-done-warnings")).toContainText("Warning: Nobody on this work order holds Lockout/tagout on");
  await expect(page.getByTestId("job-done-warnings")).toContainText("Tom Kowalczyk can't do this job on");
  await shot(page, "cert-warning-done-job");
});
