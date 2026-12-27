import { expect, test, type Page } from "@playwright/test";
// Placed here by shell from modules/scheduling/tests/e2e (scheduling 84d33e6, not-found page); the import is "./local" here.
import { PEOPLE, testPassword } from "./local";

/**
 * Explore phase 5 #19, scheduling's part (shell's request 2026-12-27; words approved by the
 * overseer): a wrong address under /m/scheduling/ says "We couldn't find that page." It used to
 * jump to the Schedule with no message. Written by scheduling for shell's apps/web/tests (the
 * "e2e" project). Doesn't change the database.
 */

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page.getByTestId("screen-home")).toBeVisible();
}

for (const who of ["dana", "marcus"] as const) {
  test(`${who}: a wrong address under /m/scheduling/ says we couldn't find that page`, async ({ page }) => {
    await signIn(page, PEOPLE[who].email);
    for (const path of ["/m/scheduling/no-such-page", "/m/scheduling/job", "/m/scheduling/job/x/y"]) {
      await page.goto(path);
      await expect(page.getByTestId("screen-not-found")).toContainText("We couldn't find that page.");
      await expect(page.getByTestId("screen-schedule")).toHaveCount(0);
      expect(new URL(page.url()).pathname).toBe(path); // the address stays as typed
    }
    // The Schedule itself still opens.
    await page.goto("/m/scheduling");
    await expect(page.getByTestId("screen-schedule")).toBeVisible();
    await expect(page.getByTestId("screen-not-found")).toHaveCount(0);
  });
}
