import { expect, test, type Page } from "@playwright/test";
// In apps/web/tests this is "./local".
import { resetDatabase, testPassword } from "../../../../apps/web/tests/local";

/**
 * Click-through pass 3 (2026-12-19), item 1, and slice 5.9 (Derek 2026-12-23): a tech (Tom) can't read
 * other people's rows (own only, audit C3), but sees their names (foundation_person_name_v1, names only,
 * own shop only). The Jobs list and the Job page must never say "null", show the person's name, never
 * an Other Shop name, and a person he can't read must not show a red Problem badge. Seed fact used: job 1353 (the tester saw it on 1364; Inspection, no certifications
 * needed) is scheduled for Aaron Little. Priya (office) still sees Aaron's name. Reads only.
 */

test.beforeAll(() => resetDatabase());

const TOM = "tom.kowalczyk@grandriver.test";
const PRIYA = "priya.raman@grandriver.test";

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
}

test("pass 3: Tom's Jobs list never says null", async ({ page }) => {
  await signIn(page, TOM);
  await page.goto("/m/jobs");
  await expect(page.getByTestId("job-row").first()).toBeVisible({ timeout: 15_000 });
  await expect(page.getByTestId("job-row").filter({ hasText: /null, / })).toHaveCount(0);
  await expect(page.getByTestId("job-row").filter({ hasText: "Aaron Little, " }).first()).toBeVisible();
  await shot(page, "pass3-tom-list");
});

test("pass 3: Tom on Aaron's job 1353: Aaron's name, no Problem badge", async ({ page }) => {
  await signIn(page, TOM);
  await openJob(page, 1353);
  const assigned = page.getByTestId("job-assigned");
  await expect(assigned).toBeVisible({ timeout: 15_000 });
  await expect(assigned).toContainText(/^Aaron Little, [A-Z][a-z]{2} \d{1,2}, \d{4}/);
  await expect(assigned).not.toContainText("null");
  await expect(assigned.getByText("Problem", { exact: true })).toHaveCount(0);
  await shot(page, "pass3-tom-1353");
});

test("pass 3: Priya on job 1353 still sees Aaron Little, no Problem badge", async ({ page }) => {
  await signIn(page, PRIYA);
  await openJob(page, 1353);
  const assigned = page.getByTestId("job-assigned");
  await expect(assigned).toContainText(/^Aaron Little, /, { timeout: 15_000 });
  await expect(assigned.getByText("Problem", { exact: true })).toHaveCount(0);
});
