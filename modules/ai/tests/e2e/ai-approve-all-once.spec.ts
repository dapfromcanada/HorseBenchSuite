import { expect, test, type Page } from "@playwright/test";
// In apps/web/tests this is "./local".
import { PEOPLE, testPassword } from "../../../../apps/web/tests/local";

/**
 * Second exploratory pass #4 (2026-12-31): Schedule all pressed twice at once said "0 scheduled."
 * after scheduling 7, because the second press's answer replaced the first's. Now only one press
 * goes through, both buttons wait while it works, and the count is that press's.
 * Also: a suggestion with two certification warnings showed none of them after Approve all (the
 * second blanked the first); both must show.
 * The AI service and ai's own database calls are answered here, so the timing is always the same
 * and nothing in the database changes.
 */

const LOG = "a1000000-0000-4000-8000-000000000001";
const id = (n: number) => `a2000000-0000-4000-8000-00000000000${n}`;
const W1 = "Warning: Tom Kowalczyk can't do this job on Jan 4, 2027: Lockout/tagout expired on Dec 19, 2026.";
const W2 = "Warning: Tom Kowalczyk can't do this job on Jan 4, 2027: Forklift is missing.";
const CORS = { "access-control-allow-origin": "*", "access-control-allow-headers": "*" };

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page.getByTestId("screen-home")).toBeVisible();
}

test("explore pass 2 #4: Schedule all pressed twice runs once, counts 7 and keeps every warning", async ({ page }) => {
  let calls = 0;
  let approved = false;
  let release = () => {};
  const held = new Promise<void>((done) => (release = done));

  await page.route("**/suggest", (route) =>
    route.fulfill({
      headers: CORS,
      json: { status: "suggested", message: "7 suggestions for 7 open jobs.", agent_log_id: LOG, saved: 7, dropped: 0, open_jobs: 7, no_one_free: 0 },
    }),
  );
  await page.route("**/rest/v1/ai_suggestion_v1*", (route) =>
    route.fulfill({
      headers: CORS,
      json: [1, 2, 3, 4, 5, 6, 7].map((n) => ({
        id: id(n), job_id: id(n), job_number: 9000 + n, job_type_name: "Service", person_name: "Tom Kowalczyk",
        work_on: "2027-01-04", start_time: `${String(8 + n).padStart(2, "0")}:00:00`, reason: "Closest to the shop.",
        status: approved ? "approved" : "proposed",
      })),
    }),
  );
  await page.route("**/rest/v1/rpc/ai_approve_all", async (route) => {
    calls += 1;
    const first = calls === 1;
    await held;
    approved = true;
    await route.fulfill({ headers: CORS, json: [{ scheduled: first ? 7 : 0, stale: 0 }] });
  });
  await page.route("**/rest/v1/rpc/ai_suggestion_warnings", (route) =>
    route.fulfill({
      headers: CORS,
      json: [{ suggestion_id: id(1), warning: W1 }, { suggestion_id: id(1), warning: W2 }, { suggestion_id: id(2), warning: W1 }],
    }),
  );

  await signIn(page, PEOPLE.priya.email);
  await page.goto("/m/scheduling");
  await page.getByTestId("ai-suggest-button").click();
  await page.getByTestId("ai-approve-all").click();
  const dialog = page.getByRole("dialog");
  await expect(dialog).toContainText("Schedule all 7?");

  // Two presses before the screen can redraw.
  await dialog.getByRole("button", { name: "Schedule all", exact: true }).evaluate((b: HTMLElement) => {
    b.click();
    b.click();
  });
  // Soft checks from here, so one failure doesn't hide the others.
  // While it works: disabled, and it doesn't say it is deleting.
  await expect.soft(dialog.getByRole("button", { name: "Schedule all", exact: true })).toBeDisabled();
  release();

  const panel = page.getByTestId("ai-suggest");
  await expect(dialog).toHaveCount(0);
  await expect(panel.getByTestId(`ai-suggestion-${id(7)}`)).toContainText("Approved");
  await expect.soft(panel).toContainText("7 scheduled.");
  await expect.soft(panel).not.toContainText("0 scheduled.");
  expect.soft(calls, "presses that reached the database").toBe(1);

  // Every warning shows: both on the first row, one on the second.
  await expect.soft(panel.getByTestId(`ai-suggestion-${id(1)}`)).toContainText(`${W1} ${W2}`);
  await expect.soft(panel.getByTestId(`ai-suggestion-${id(2)}`)).toContainText(W1);
});