import { expect, test, type Page } from "@playwright/test";
// In apps/web/tests this is "./local".
import { api, resetDatabase, testPassword, tokenFor } from "../../../../apps/web/tests/local";

/**
 * Phase 5 slice 5.1 (Derek, 2026-12-19): the jobs buttons follow the 'jobs' permission and the
 * Job page's scheduling buttons the 'schedule' permission (foundation_caller_can), not the role. Dana (admin) switches it on for Tom (tech) and off for
 * Priya (office) through foundation's own function.
 * - Tom, on: Add job on the Jobs list; on Aaron's job 1353, Cancel job, Edit job and Mark done,
 *   but not scheduling's Move or Take off schedule (those stay office only).
 * - Priya, off: no Add job; on job 1353, Move and Take off schedule, but no Cancel, Edit or Mark done.
 * - Tom with 'schedule' on and 'jobs' off: scheduling's buttons (Move, Take off schedule), no jobs ones.
 * Seed fact: job 1353 (Inspection) is scheduled for Aaron Little. Changes the database: resets
 * before and after.
 */

const TOM = { email: "tom.kowalczyk@grandriver.test", id: "d1000000-0000-4000-8000-000000000005" };
const PRIYA = { email: "priya.raman@grandriver.test", id: "d1000000-0000-4000-8000-000000000002" };
const DANA = "dana.whitfield@grandriver.test";

// Slice 5.5: Quotes required is on by default, which puts "New quote" in place of "Add job". These
// tests are about "Add job", so Dana turns Quotes required off for Grand River first.
test.beforeAll(async () => {
  test.setTimeout(180_000);
  await resetDatabase();
  await quotesRequiredOff();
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

async function setSwitch(userId: string, permission: string, isOn: boolean) {
  const r = await api("/rest/v1/rpc/foundation_set_person_permission", {
    method: "POST",
    bearer: await token(DANA),
    body: { user_id: userId, permission, is_on: isOn },
  });
  expect(r.status, JSON.stringify(r.body)).toBeLessThan(300);
}

async function quotesRequiredOff() {
  const r = await api("/rest/v1/money_settings?client_id=eq.d1000000-0000-4000-8000-000000000000", {
    method: "PATCH",
    bearer: await token(DANA),
    body: { quotes_required: false },
  });
  expect(r.status, JSON.stringify(r.body)).toBeLessThan(300);
  expect((r.body as unknown[]).length, "Grand River's money settings row").toBe(1);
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

const button = (page: Page, name: string) => page.getByTestId("screen-job").getByRole("button", { name, exact: true });

test("slice 5.1: Tom with jobs switched on gets the jobs buttons, not scheduling's", async ({ page }) => {
  await setSwitch(TOM.id, "jobs", true);
  await signIn(page, TOM.email);
  await page.goto("/m/jobs");
  await expect(page.getByRole("button", { name: "Add job" })).toBeVisible({ timeout: 15_000 });
  await openJob(page, 1353);
  await expect(button(page, "Cancel job")).toBeVisible();
  await expect(button(page, "Edit job")).toBeVisible();
  await expect(button(page, "Mark done")).toBeVisible();
  await expect(button(page, "Move")).toHaveCount(0);
  await expect(button(page, "Take off schedule")).toHaveCount(0);
  await shot(page, "perm-tom-jobs-on-1353");
});

test("slice 5.1: Priya with jobs switched off keeps scheduling's buttons only", async ({ page }) => {
  await setSwitch(PRIYA.id, "jobs", false);
  await signIn(page, PRIYA.email);
  await page.goto("/m/jobs");
  await expect(page.getByTestId("job-row").first()).toBeVisible({ timeout: 15_000 });
  await expect(page.getByRole("button", { name: "Add job" })).toHaveCount(0);
  await openJob(page, 1353);
  await expect(button(page, "Move")).toBeVisible();
  await expect(button(page, "Take off schedule")).toBeVisible();
  await expect(button(page, "Cancel job")).toHaveCount(0);
  await expect(button(page, "Edit job")).toHaveCount(0);
  await expect(button(page, "Mark done")).toHaveCount(0);
  await shot(page, "perm-priya-jobs-off-1353");
});

test("slice 5.1: Tom with schedule on and jobs off gets scheduling's buttons only", async ({ page }) => {
  await setSwitch(TOM.id, "jobs", false);
  await setSwitch(TOM.id, "schedule", true);
  await signIn(page, TOM.email);
  await page.goto("/m/jobs");
  await expect(page.getByTestId("job-row").first()).toBeVisible({ timeout: 15_000 });
  await expect(page.getByRole("button", { name: "Add job" })).toHaveCount(0);
  await openJob(page, 1353);
  await expect(button(page, "Move")).toBeVisible();
  await expect(button(page, "Take off schedule")).toBeVisible();
  await expect(button(page, "Cancel job")).toHaveCount(0);
  await expect(button(page, "Edit job")).toHaveCount(0);
  await expect(button(page, "Mark done")).toHaveCount(0);
  await shot(page, "perm-tom-schedule-on-1353");
});