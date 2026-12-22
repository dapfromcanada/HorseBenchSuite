import { expect, test, type Page } from "@playwright/test";
import { GRAND_RIVER_ID, setQuotesRequired, testPassword } from "./local";

/**
 * jobs: a tech reaches My jobs by clicking, from the menu's Jobs item (overseer's
 * 2026-12-07-overseer-my-jobs-link). The menu has one item per module, so jobs' own list page
 * carries a "My jobs" button (modules/jobs/ui/JobsList.tsx, test id go-my-jobs). Written by jobs
 * for shell's apps/web/tests; the same steps were run by hand on jobs/phase2. Reads only: safe
 * in any order and in the default (desktop) project, like modules.spec.ts.
 */

const TOM = "tom.kowalczyk@grandriver.test";
const PRIYA = "priya.raman@grandriver.test";

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));
}

const menu = (page: Page) => page.getByRole("navigation", { name: "Menu" });

// Slice 5.5: "Quotes required" is on by default, and then the Jobs page offers "New quote" in place
// of "Add job". These tests still test Add job, so Grand River has it off while they run (approved
// by the overseer, 2026-12-21).
test.beforeAll(async () => setQuotesRequired(GRAND_RIVER_ID, false));
test.afterAll(async () => setQuotesRequired(GRAND_RIVER_ID, true));

test("a tech gets from the menu's Jobs to My jobs by clicking", async ({ page }) => {
  await signIn(page, TOM);
  await menu(page).getByRole("link", { name: "Jobs" }).click();
  await expect(page.getByTestId("screen-jobs")).toBeVisible();
  await expect(page.getByRole("button", { name: "Add job" })).toHaveCount(0);
  await page.getByRole("button", { name: "My jobs", exact: true }).click();
  await expect(page).toHaveURL(/\/m\/jobs\/tablet$/);
  await expect(page.getByTestId("screen-my-jobs")).toBeVisible();
  await expect(page.getByTestId("offline-banner")).toBeVisible();
});

test("the office sees My jobs beside Add job", async ({ page }) => {
  await signIn(page, PRIYA);
  await menu(page).getByRole("link", { name: "Jobs" }).click();
  await expect(page.getByTestId("screen-jobs")).toBeVisible();
  await expect(page.getByRole("button", { name: "My jobs", exact: true })).toBeVisible();
  await expect(page.getByRole("button", { name: "Add job" })).toBeVisible();
});