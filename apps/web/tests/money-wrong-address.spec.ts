import { expect, test, type Page } from "@playwright/test";
// Placed here by shell from modules/money/tests/e2e (money 17be257, not-found page); the import is "./local" here.
import { PEOPLE, testPassword } from "./local";

/**
 * Explore phase 5 #19 (shell's request, words approved by the overseer 2026-12-27), written by money
 * for shell's apps/web/tests (the "e2e" project): a made-up address under /m/money/ says "We couldn't
 * find that page." and stays as typed. It used to jump to Invoices with no message. Doesn't change
 * the database.
 */

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page.getByTestId("screen-home")).toBeVisible();
}

for (const path of [
  "/m/money/no-such-page",
  "/m/money/job/d1000000-0000-4000-8000-00000000abcd/final/new",
  "/m/money/quotes/x/y/z",
]) {
  test(`${path} says we couldn't find that page, not Invoices`, async ({ page }) => {
    await signIn(page, PEOPLE.dana.email);
    await page.goto(path);
    await expect(page.getByTestId("screen-not-found")).toContainText("We couldn't find that page.");
    await expect(page.getByTestId("screen-invoices")).toHaveCount(0);
    expect(new URL(page.url()).pathname).toBe(path);
  });
}

test("the real addresses still open: Invoices, Quotes and Money settings", async ({ page }) => {
  await signIn(page, PEOPLE.dana.email);
  for (const [path, screen] of [
    ["/m/money", "screen-invoices"],
    ["/m/money/quotes", "screen-quotes"],
    ["/m/money/settings", "screen-money-settings"],
  ] as const) {
    await page.goto(path);
    await expect(page.getByTestId(screen)).toBeVisible();
    await expect(page.getByTestId("screen-not-found")).toHaveCount(0);
  }
});
