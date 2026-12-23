import { expect, test, type Page } from "@playwright/test";
// In apps/web/tests this is "./local".
import { api, resetDatabase, testPassword, tokenFor } from "../../../../apps/web/tests/local";

/**
 * The slice 5.2 gap (overseer 2026-12-23, AUDIT_LOG P5-1): the Work order page picks the supervisor
 * and crew for work order 2 and up, through the page, not the API.
 * Setup (API): one of Marcus's scheduled jobs gets work order 2 today, needing Welding.
 * - Priya (office, 'schedule'): sets Aaron Little as supervisor, adds Jordan Price to the crew (the
 *   yellow box says "Saved." and warns that nobody on it holds Welding; it still saves), then
 *   removes Jordan. Each change shows on the page.
 * - Marcus (tech, no 'schedule'): the same page shows who's on it, with no picker and no buttons.
 * Changes the database: resets before and after.
 */

const MARCUS = { email: "marcus.bell@grandriver.test", id: "d1000000-0000-4000-8000-000000000003" };
const PRIYA = "priya.raman@grandriver.test";

let jobId = "";
let number = 0;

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

test.beforeAll(async () => {
  test.setTimeout(180_000);
  await resetDatabase();
  const priya = await token(PRIYA);
  const today = new Date().toLocaleDateString("en-CA", { timeZone: "America/Toronto" });
  const jobs = (await call(
    priya,
    `/rest/v1/scheduling_assignment_v1?user_id=eq.${MARCUS.id}&job_status=eq.scheduled&select=job_id,job_number&order=job_number`,
    "GET",
  )) as { job_id: string }[];
  expect(jobs.length, "Marcus has a scheduled job").toBeGreaterThan(0);
  jobId = jobs[0].job_id;
  const welding = (await call(priya, "/rest/v1/people_certification_kind_v1?name=eq.Welding&select=id", "GET")) as { id: string }[];
  expect(welding.length, "the Welding kind").toBe(1);
  const wo = (await call(priya, "/rest/v1/rpc/jobs_save_work_order", "POST", {
    work_order_id: null, job_id: jobId, title: "Rig and move", work_on: today, start_time: null,
    expected_minutes: null, notes: null, kind_ids: [welding[0].id],
  })) as string;
  const rows = (await call(priya, `/rest/v1/work_order_v1?id=eq.${wo}&select=number`, "GET")) as { number: number }[];
  number = rows[0].number;
  expect(number).toBeGreaterThan(1);
});
test.afterAll(async () => {
  test.setTimeout(180_000);
  await resetDatabase();
});

test("the office staffs work order 2 on the page: supervisor, crew add and remove, the warning shows", async ({ page }) => {
  await signIn(page, PRIYA);
  await page.goto(`/m/jobs/job/${jobId}/work-orders/${number}`);
  const crew = page.getByTestId("work-order-crew");
  await expect(crew).toBeVisible({ timeout: 15_000 });
  await expect(page.getByTestId("work-order-crew-supervisor")).toHaveText("Nobody yet");
  await expect(crew).toContainText("No crew yet.");
  await shot(page, "work-order-crew-empty");

  // Supervisor: Aaron Little.
  await page.getByLabel("Set supervisor").selectOption({ label: "Aaron Little" });
  await crew.getByRole("button", { name: "Set supervisor" }).click();
  await expect(page.getByTestId("work-order-crew-saved")).toContainText("Saved.");
  await expect(page.getByTestId("work-order-crew-supervisor")).toHaveText("Aaron Little", { timeout: 15_000 });

  // Crew: Jordan Price. Nobody on it holds Welding: it saves, with the warning.
  await page.getByLabel("Add to crew").selectOption({ label: "Jordan Price" });
  await crew.getByRole("button", { name: "Add person" }).click();
  const saved = page.getByTestId("work-order-crew-saved");
  await expect(saved).toContainText("Saved.");
  await expect(saved).toContainText("Warning: Nobody on this work order holds Welding");
  await expect(page.getByTestId("work-order-crew-person")).toHaveText(/Jordan Price/, { timeout: 15_000 });
  await expect(page.getByTestId("work-order-warnings")).toContainText("Welding");
  await shot(page, "work-order-crew-warning");

  // Remove Jordan.
  await crew.getByRole("button", { name: "Remove Jordan Price" }).click();
  await expect(page.getByTestId("work-order-crew-person")).toHaveCount(0, { timeout: 15_000 });
  await expect(crew).toContainText("No crew yet.");

  // The Work orders tab on the Job page shows Aaron as supervisor.
  await page.goto(`/m/jobs/job/${jobId}`);
  await page.getByRole("tab", { name: "Work orders" }).click();
  await expect(page.getByTestId("work-order-row").filter({ hasText: "Rig and move" })).toContainText("Aaron Little", { timeout: 15_000 });
});

test("a tech without 'schedule' sees who's on it, with no picker", async ({ page }) => {
  await signIn(page, MARCUS.email);
  await page.goto(`/m/jobs/job/${jobId}/work-orders/${number}`);
  await expect(page.getByTestId("screen-work-order")).toContainText("Rig and move", { timeout: 15_000 });
  await expect(page.getByText("Supervisor", { exact: true }).first()).toBeVisible();
  await expect(page.getByTestId("work-order-crew")).toHaveCount(0);
  await expect(page.getByRole("button", { name: /Add person|Set supervisor|Change supervisor|Remove/ })).toHaveCount(0);
  await shot(page, "work-order-crew-tech");
});
