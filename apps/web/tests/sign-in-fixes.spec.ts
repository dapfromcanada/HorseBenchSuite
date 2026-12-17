import { expect, test, type Page } from "@playwright/test";
import { PEOPLE, testPassword } from "./local";

/**
 * The exploratory pass of 2026-12-12 (oversight/AUDIT_LOG.md, "Exploratory pass 2026-12-12"):
 *   E14 an empty Sign in isn't a wrong password: it asks for both, with its own code.
 *   E15 signing in from a link (signed out, /m/inventory) lands on that page, not Home.
 * Reads only.
 */

async function fillAndSignIn(page: Page, email: string, password: string) {
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(password);
  await page.getByRole("button", { name: "Sign in" }).click();
}

test("E14: an empty Sign in asks for the email and password", async ({ page }) => {
  await page.goto("/sign-in");
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page.getByTestId("error-message")).toHaveText("Enter your email and password.");
  await expect(page.getByTestId("error-details")).toContainText("Error code: SIGNIN-EMPTY");
  // Only one of the two: the same.
  await fillAndSignIn(page, PEOPLE.priya.email, "");
  await expect(page.getByTestId("error-message")).toHaveText("Enter your email and password.");
  // A real wrong password still gets the usual answer.
  await fillAndSignIn(page, PEOPLE.priya.email, "not-the-password-123");
  await expect(page.getByTestId("error-message")).toHaveText("Email or password is wrong.");
});

test("E15: signing in from a link lands on that page", async ({ page }) => {
  await page.goto("/m/inventory");
  await expect(page.getByTestId("screen-sign-in")).toBeVisible();
  await fillAndSignIn(page, PEOPLE.priya.email, testPassword());
  await expect(page.getByTestId("screen-parts")).toBeVisible();
  await expect(page).toHaveURL(/\/m\/inventory$/);

  // Signing out and in again from Sign in itself goes Home, as before.
  await page.goto("/");
  await page.getByRole("button", { name: "Sign out" }).click();
  await expect(page.getByTestId("screen-sign-in")).toBeVisible();
  await fillAndSignIn(page, PEOPLE.priya.email, testPassword());
  await expect(page.getByTestId("screen-home")).toBeVisible();
  await expect(page).toHaveURL(/\/$/);
});

test("E15: a link to a page that isn't there still lands Home after sign-in", async ({ page }) => {
  await page.goto("/m/nothing-here");
  await expect(page.getByTestId("screen-sign-in")).toBeVisible();
  await fillAndSignIn(page, PEOPLE.priya.email, testPassword());
  await expect(page.getByTestId("screen-home").or(page.getByText(/not built|isn't on/i)).first()).toBeVisible();
});
