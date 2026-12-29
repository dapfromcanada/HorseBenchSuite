import { expect, test, type Page } from "@playwright/test";
// Placed here by shell from modules/jobs/tests/e2e (jobs 380df8c, explore #15); the import is "./local" here.
import { api, GRAND_RIVER_ID, resetDatabase, setQuotesRequired, testPassword, tokenFor } from "./local";

/**
 * Explore #15 (Derek decided 2026-12-29, "Yes, let them"; words "Add job" approved by the overseer):
 * with "Quotes required" on, a person who may add jobs but has no Quotes switch still gets "Add job"
 * on the Jobs page, so work can still come in without a quote. Before, they got no button at all.
 * - Priya (office), Quotes switched Off by Dana: "Add job", no "New quote".
 * - Dana (admin, Quotes): "New quote", no "Add job".
 * - Marcus (tech, may not add jobs): neither.
 * Changes the database: resets before and after (puts Quotes required and Priya's switch back).
 */

const PRIYA = { email: "priya.raman@grandriver.test", id: "d1000000-0000-4000-8000-000000000002" };
const DANA = "dana.whitfield@grandriver.test";
const MARCUS = "marcus.bell@grandriver.test";

test.beforeAll(async () => {
  test.setTimeout(180_000);
  await resetDatabase();
  await setQuotesRequired(GRAND_RIVER_ID, true);
  const r = await api("/rest/v1/rpc/foundation_set_person_permission", {
    method: "POST",
    bearer: await token(DANA),
    body: { user_id: PRIYA.id, permission: "quotes", is_on: false },
  });
  expect(r.status, `foundation_set_person_permission: ${JSON.stringify(r.body)}`).toBeLessThan(300);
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

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));
}

/** The Jobs list, loaded (a "Job N" link shows), so a missing button is really missing. */
async function jobsList(page: Page, email: string) {
  await signIn(page, email);
  await page.goto("/m/jobs");
  const screen = page.getByTestId("screen-jobs");
  await expect(screen.getByRole("link", { name: /^Job \d+$/ }).first()).toBeVisible({ timeout: 15_000 });
  await expect(page.getByTestId("go-my-jobs")).toBeVisible();
  return {
    addJob: page.getByRole("button", { name: "Add job", exact: true }),
    newQuote: page.getByTestId("jobs-new-quote"),
  };
}

test("explore #15: Priya without Quotes still gets Add job with Quotes required on", async ({ page }) => {
  const { addJob, newQuote } = await jobsList(page, PRIYA.email);
  await expect(addJob).toBeVisible();
  await expect(newQuote).toHaveCount(0);
});

test("explore #15: Dana with Quotes gets New quote in place of Add job", async ({ page }) => {
  const { addJob, newQuote } = await jobsList(page, DANA);
  await expect(newQuote).toBeVisible();
  await expect(newQuote).toHaveText("New quote");
  await expect(addJob).toHaveCount(0);
});

test("explore #15: Marcus (tech) gets neither", async ({ page }) => {
  const { addJob, newQuote } = await jobsList(page, MARCUS);
  await expect(addJob).toHaveCount(0);
  await expect(newQuote).toHaveCount(0);
});
