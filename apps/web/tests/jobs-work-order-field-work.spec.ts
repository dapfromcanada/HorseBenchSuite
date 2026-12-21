import { expect, test, type Page } from "@playwright/test";
// Placed here by shell from modules/jobs/tests/e2e (slice 5.3); the import is "./local" here.
import { api, resetDatabase, testPassword, tokenFor } from "./local";

/**
 * Slice 5.3 (Derek approved 2026-12-20): field work per work order, on the office's screens.
 * Priya adds work order 2 to one of Tom's scheduled jobs, with Aaron supervising and Jordan on
 * the crew. Aaron takes it out: the Job page's Work orders tab says "Out on Aaron Little's tablet".
 * Aaron checks it in with time for himself and Jordan: the tab shows its time, and the Work order
 * page's Time tab lists each person's line. Changes the database: resets before and after.
 */

const TOM = "d1000000-0000-4000-8000-000000000005";
const AARON = { email: "aaron.little@grandriver.test", id: "d1000000-0000-4000-8000-000000000006" };
const JORDAN = "d1000000-0000-4000-8000-000000000008";
const PRIYA = "priya.raman@grandriver.test";
const GRAND_RIVER = "d1000000-0000-4000-8000-000000000000";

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

async function shot(page: Page, name: string) {
  if (process.env.HBS_SHOTS) await page.screenshot({ path: `${process.env.HBS_SHOTS}/${name}.png`, fullPage: true });
}

test("slice 5.3: a work order out on a tablet, then its time per person", async ({ page }) => {
  const priya = await token(PRIYA);
  const today = new Date().toLocaleDateString("en-CA", { timeZone: "America/Toronto" });

  // One of Tom's scheduled jobs.
  const rows = await api(`/rest/v1/scheduling_assignment_v1?user_id=eq.${TOM}&job_status=eq.scheduled&select=job_id,job_number&order=job_number`, { bearer: priya });
  const job = (rows.body as { job_id: string; job_number: number }[])[0];
  expect(job, JSON.stringify(rows.body)).toBeTruthy();

  // Priya: work order 2 today, Aaron supervising, Jordan on the crew.
  const wo = (await rpc(priya, "jobs_save_work_order", {
    work_order_id: null, job_id: job.job_id, title: "Rig and move", work_on: today, start_time: null,
    expected_minutes: null, notes: null, kind_ids: [],
  })) as string;
  await rpc(priya, "scheduling_set_supervisor", { work_order_id: wo, user_id: AARON.id });
  await rpc(priya, "scheduling_add_crew", { work_order_id: wo, user_id: JORDAN });

  // Aaron takes it out.
  const aaron = await token(AARON.email);
  const packet = (await rpc(aaron, "jobs_check_out_work_order", { work_order_id: wo, device_id: "tablet-e2e" })) as { checkout_id: string };

  await signIn(page, PRIYA);
  await page.goto(`/m/jobs/job/${job.job_id}`);
  await page.getByRole("tab", { name: "Work orders" }).click();
  await expect(page.getByTestId("work-order-out")).toContainText("Out on Aaron Little's tablet", { timeout: 15_000 });
  await shot(page, "work-orders-out");

  // Aaron checks it in: 90 minutes for himself, 30 for Jordan.
  const answer = (await rpc(aaron, "jobs_check_in", {
    checkin: {
      id: crypto.randomUUID(), checkout_id: packet.checkout_id, client_id: GRAND_RIVER, user_id: AARON.id, done_on: today,
      time_entries: [
        { id: crypto.randomUUID(), minutes: 90, user_id: AARON.id },
        { id: crypto.randomUUID(), minutes: 30, user_id: JORDAN },
      ],
      notes: [], photos: [], parts_used: [],
    },
  })) as { outcome: string };
  expect(answer.outcome).toBe("applied");

  await page.reload();
  await page.getByRole("tab", { name: "Work orders" }).click();
  await expect(page.getByTestId("work-order-row").nth(1)).toContainText("2 h");
  await expect(page.getByTestId("work-order-out")).toHaveCount(0);

  await page.goto(`/m/jobs/job/${job.job_id}/work-orders/2`);
  await page.getByRole("tab", { name: "Time" }).click();
  await expect(page.getByTestId("work-order-time-row")).toHaveCount(2, { timeout: 15_000 });
  await expect(page.getByTestId("work-order-time")).toContainText("Aaron Little");
  await expect(page.getByTestId("work-order-time")).toContainText("1 h 30 min");
  await expect(page.getByTestId("work-order-time")).toContainText("Jordan Price");
  await expect(page.getByTestId("work-order-time")).toContainText("30 min");
  await shot(page, "work-order-time");

  // Parts is on for Grand River: the Work order page has inventory's Parts tab.
  await page.getByRole("tab", { name: "Parts" }).click();
  await expect(page.getByRole("tab", { name: "Parts" })).toHaveAttribute("aria-selected", "true");
  await expect(page.getByRole("tabpanel")).not.toContainText("Loading", { timeout: 15_000 });
  await shot(page, "work-order-parts");
});
