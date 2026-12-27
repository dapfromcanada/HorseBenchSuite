import { expect, test, type Page } from "@playwright/test";
import { PEOPLE, testPassword } from "./local";

/**
 * Explore phase 5 #19 (overseer 2026-12-27; words approved): an address the app doesn't know no
 * longer jumps Home with no message. Signed in, it says "We couldn't find that page." with a link
 * Home. Signed out, every address still goes to Sign in (nothing is shown without signing in).
 * Doesn't change the database.
 */

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page.getByTestId("screen-home")).toBeVisible();
}

test("signed in, an unknown address says we couldn't find that page, with a link Home", async ({ page }) => {
  await signIn(page, PEOPLE.dana.email);
  for (const path of ["/no-such-page", "/settings/nothing-here", "/setup/x/y"]) {
    await page.goto(path);
    const screen = page.getByTestId("screen-not-found");
    await expect(screen).toContainText("We couldn't find that page.");
    await expect(page).toHaveURL(new RegExp(`${path.replace(/\//g, "\\/")}$`));
  }
  await page.getByTestId("screen-not-found").getByRole("link", { name: "Home" }).click();
  await expect(page.getByTestId("screen-home")).toBeVisible();
});

test("signed out, an unknown address still goes to Sign in", async ({ page }) => {
  await page.goto("/no-such-page");
  await expect(page.getByTestId("screen-sign-in")).toBeVisible();
  await expect(page.getByTestId("screen-not-found")).toHaveCount(0);
});
