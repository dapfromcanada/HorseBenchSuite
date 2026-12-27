import { expect, test, type Page } from "@playwright/test";
// Placed here by shell from modules/jobs/tests/e2e (jobs 066ef41, not-found page); the import is "./local" here.
import { testPassword } from "./local";

/**
 * Explore phase 5 #19 (shell's note 2026-12-27): a made-up address under /m/jobs/ shows the shared
 * "Page not found" screen (screen-not-found, "We couldn't find that page.") and keeps the address
 * as typed. Before, it jumped to the Jobs list with no message.
 * Seen: /m/jobs/<id> (missing /job/) and /m/jobs/mine. Reads only; changes nothing.
 */

const DANA = "dana.whitfield@grandriver.test";

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));
}

for (const path of ["/m/jobs/mine", "/m/jobs/d1000000-0000-4000-8000-000000000000", "/m/jobs/job/x/nothing-here"]) {
  test(`explore #19: ${path} says the page was not found`, async ({ page }) => {
    await signIn(page, DANA);
    await page.goto(path);
    const screen = page.getByTestId("screen-not-found");
    await expect(screen).toBeVisible();
    await expect(screen).toContainText("We couldn't find that page.");
    await expect(screen.getByRole("link", { name: "Home" })).toBeVisible();
    await expect(page.getByTestId("screen-jobs")).toHaveCount(0);
    expect(new URL(page.url()).pathname).toBe(path);
  });
}
