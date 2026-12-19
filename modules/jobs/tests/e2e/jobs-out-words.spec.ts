import { expect, test, type Page } from "@playwright/test";
// In apps/web/tests this is "./local".
import { resetDatabase, testPassword } from "../../../../apps/web/tests/local";

/**
 * X9 wording fix 5 (Derek, DECISIONS 2026-12-18): a job that is out on a tablet shows
 * "This job is out on <tech>'s tablet. Recall it first." on its Edit and Mark done pages, instead
 * of the edit form (whose Save the database refuses) or Mark done's wrong reason ("Schedule this
 * job before marking it done."). Seed fact used: Grand River's job 1350 is out on Aaron Little's
 * tablet. The test only reads; it resets before itself so the seed is as written.
 */

test.beforeAll(() => resetDatabase());

const PRIYA = "priya.raman@grandriver.test";
const OUT = "This job is out on Aaron Little's tablet. Recall it first.";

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

async function openJob1350(page: Page): Promise<string> {
  await page.goto("/m/jobs");
  await page.getByLabel("Search by job number, customer or machine").fill("1350");
  await page.getByRole("link", { name: "Job 1350" }).first().click();
  await expect(page.getByTestId("job-out")).toBeVisible({ timeout: 15_000 });
  return new URL(page.url()).pathname;
}

test("X9-5: Edit on a job out on a tablet says it's out, with no form", async ({ page }) => {
  await signIn(page, PRIYA);
  const job = await openJob1350(page);
  await page.goto(`${job}/edit`);
  const screen = page.getByTestId("screen-job-form");
  await expect(screen.getByText(OUT, { exact: true })).toBeVisible({ timeout: 15_000 });
  await expect(screen.getByLabel("Description")).toHaveCount(0);
  await expect(screen.getByRole("button", { name: "Save" })).toHaveCount(0);
  await expect(screen.getByRole("button", { name: "Back to job 1350" })).toBeVisible();
  await shot(page, "x9-5-edit-out");
});

test("X9-5: Mark done on a job out on a tablet says it's out, not 'Schedule this job'", async ({ page }) => {
  await signIn(page, PRIYA);
  const job = await openJob1350(page);
  await page.goto(`${job}/done`);
  const screen = page.getByTestId("screen-mark-done");
  await expect(screen.getByText(OUT, { exact: true })).toBeVisible({ timeout: 15_000 });
  await expect(screen.getByText("Schedule this job before marking it done.")).toHaveCount(0);
  await expect(screen.getByRole("button", { name: "Mark done" })).toHaveCount(0);
  await expect(screen.getByRole("button", { name: "Back to job 1350" })).toBeVisible();
  await shot(page, "x9-5-done-out");
});
