import { expect, test, type Page } from "@playwright/test";
// Placed here by shell from modules/jobs/tests/e2e (jobs 59d540b, explore #16); the import is "./local" here.
import { api, GRAND_RIVER_ID, resetDatabase, testPassword, tokenFor } from "./local";

/**
 * Explore #16 (Derek decided 2026-12-30, "Yes, warn"): seed job 1347's work order 2 waits for work
 * order 1. Priya books work order 1 for 9:00 to 12:00 and work order 2 for 10:00 the same day (two
 * weeks out). The save goes through (a warning, never a block), and work order 2's page warns
 * "Waits for WO 1 <title>, which is booked until 12:00 PM on <day>." Moved to 12:00, it goes away.
 * Changes the database: resets before and after.
 */

const PRIYA = "priya.raman@grandriver.test";

type Wo = { id: string; number: number; title: string };
let jobId = "";
let wo: Record<number, Wo> = {};
let day = "";

test.beforeAll(async () => {
  test.setTimeout(180_000);
  await resetDatabase();
  const t = await token(PRIYA);
  const jobs = (await api(`/rest/v1/jobs?number=eq.1347&client_id=eq.${GRAND_RIVER_ID}&select=id`, { bearer: t })).body as { id: string }[];
  jobId = jobs[0].id;
  const rows = (await api(`/rest/v1/work_orders?job_id=eq.${jobId}&number=in.(1,2)&select=id,number,title`, { bearer: t })).body as Wo[];
  wo = Object.fromEntries(rows.map((r) => [r.number, r]));
  const d = new Date(Date.now() + 14 * 24 * 3600 * 1000);
  day = d.toLocaleDateString("en-CA", { timeZone: "America/Toronto" });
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

/** Book a work order as Priya, as the Work order form's Save does. */
async function book(n: number, startTime: string, minutes: number) {
  const r = await api("/rest/v1/rpc/jobs_save_work_order", {
    method: "POST",
    bearer: await token(PRIYA),
    body: {
      work_order_id: wo[n].id, job_id: null, title: wo[n].title, work_on: day,
      start_time: startTime, expected_minutes: minutes, notes: null, kind_ids: null,
    },
  });
  expect(r.status, `jobs_save_work_order: ${JSON.stringify(r.body)}`).toBeLessThan(300);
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

test("explore #16: WO 2 booked at 10:00 while WO 1 runs 9:00 to 12:00 warns, and the warning goes once it starts at 12:00", async ({ page }) => {
  await book(1, "09:00", 180);
  await book(2, "10:00", 60);
  const [y, m, d] = day.split("-").map(Number);
  const dayWords = new Date(y, m - 1, d).toLocaleDateString("en-US", { month: "short", day: "numeric", year: "numeric" });
  const words = `Waits for WO 1 ${wo[1].title}, which is booked until 12:00 PM on ${dayWords}.`;

  await signIn(page, PRIYA);
  await page.goto(`/m/jobs/job/${jobId}/work-orders/2`);
  const warnings = page.getByTestId("work-order-warnings");
  await expect(warnings).toContainText(words, { timeout: 15_000 });
  await shot(page, "explore-16-booked-too-early");

  await book(2, "12:00", 60);
  await page.reload();
  await expect(page.getByText(wo[2].title).first()).toBeVisible({ timeout: 15_000 });
  await expect(page.getByText(words)).toHaveCount(0);
});
