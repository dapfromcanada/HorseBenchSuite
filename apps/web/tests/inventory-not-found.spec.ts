import { expect, test, type Page } from "@playwright/test";
// Placed here by shell from modules/inventory/tests/e2e (inventory ae79313, not-found page); the import is "./local" here.
import { PEOPLE, testPassword } from "./local";

/**
 * Explore phase 5 #19 (shell's note 2026-12-27; words approved by the overseer): an address under
 * /m/inventory/ that Parts doesn't know shows the shared "We couldn't find that page." page
 * (screen-not-found) and keeps the address as typed. Before, it jumped to the Parts list with no
 * message. Known addresses still open their screens. Doesn't change the database.
 */

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page.getByTestId("screen-home")).toBeVisible();
}

test("explore #19: an unknown address under /m/inventory says we couldn't find that page", async ({ page }) => {
  await signIn(page, PEOPLE.dana.email);
  for (const path of ["/m/inventory/no-such-page", "/m/inventory/buy/extra", "/m/inventory/part"]) {
    await page.goto(path);
    const screen = page.getByTestId("screen-not-found");
    await expect(screen).toContainText("We couldn't find that page.");
    await expect(page).toHaveURL(new RegExp(`${path.replace(/\//g, "\\/")}$`));
  }
  await page.getByTestId("screen-not-found").getByRole("link", { name: "Home" }).click();
  await expect(page.getByTestId("screen-home")).toBeVisible();

  // The Parts list and To buy still open.
  await page.goto("/m/inventory");
  await expect(page.getByRole("heading", { name: "Parts", exact: true })).toBeVisible();
  await expect(page.getByTestId("screen-not-found")).toHaveCount(0);
  await page.goto("/m/inventory/buy");
  await expect(page.getByRole("heading", { name: "To buy", exact: true })).toBeVisible();
  await expect(page.getByTestId("screen-not-found")).toHaveCount(0);
});