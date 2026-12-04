/**
 * Screenshot tests (GUI_Standards.md §12): Sign in, Forgot password, Set password, Home, Setup and
 * Business details (both as Dana, the admin), in
 * light and dark, on the desktop, tablet and phone projects. Each compares to its approved
 * image in screens.spec.ts-snapshots/. A difference fails. Update images only on purpose.
 */
import { expect, test, type Page } from "@playwright/test";
import { PEOPLE, recoveryLink, testPassword } from "./local";

const SCHEMES = ["light", "dark"] as const;

async function settle(page: Page, screen: string) {
  await expect(page.getByTestId(screen)).toBeVisible();
  // Decided by touch, not size (§6): the touch projects must get the touch layout.
  const touch = test.info().project.name !== "screens-desktop";
  await expect(page.locator("[data-layout]")).toHaveAttribute("data-layout", touch ? "touch" : "desktop");
  await page.evaluate(() => document.fonts.ready);
}

async function signInAs(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page.getByTestId("screen-home")).toBeVisible();
}

for (const scheme of SCHEMES) {
  test.describe(`${scheme}`, () => {
    test.use({ colorScheme: scheme });

    test(`sign in (${scheme})`, async ({ page }) => {
      await page.goto("/sign-in");
      await settle(page, "screen-sign-in");
      await expect(page.getByRole("link", { name: /create account/i })).toHaveCount(0);
      await expect(page).toHaveScreenshot(`sign-in-${scheme}.png`, { fullPage: true });
    });

    test(`forgot password (${scheme})`, async ({ page }) => {
      await page.goto("/forgot-password");
      await settle(page, "screen-forgot-password");
      await expect(page).toHaveScreenshot(`forgot-password-${scheme}.png`, { fullPage: true });
    });

    test(`set password (${scheme})`, async ({ page }) => {
      await page.goto(await recoveryLink(PEOPLE.priya.email));
      await settle(page, "screen-set-password");
      await expect(page.getByLabel("New password", { exact: true })).toBeVisible();
      await expect(page).toHaveScreenshot(`set-password-${scheme}.png`, { fullPage: true });
    });

    test(`setup list (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.dana.email);
      await page.goto("/setup");
      await settle(page, "screen-setup");
      await expect(page.getByTestId("setup-status-foundation")).toHaveText("Done");
      await expect(page).toHaveScreenshot(`setup-${scheme}.png`, { fullPage: true });
    });

    test(`business details (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.dana.email);
      await page.goto("/setup/business-details");
      await settle(page, "screen-business-details");
      await expect(page.getByLabel("Legal name")).toHaveValue("Grand River Machine & Repair Ltd.");
      await expect(page).toHaveScreenshot(`business-details-${scheme}.png`, { fullPage: true });
    });

    test(`home (${scheme})`, async ({ page }) => {
      await page.goto("/sign-in");
      await page.getByLabel("Email").fill(PEOPLE.priya.email);
      await page.getByLabel("Password").fill(testPassword());
      await page.getByRole("button", { name: "Sign in" }).click();
      await settle(page, "screen-home");
      await expect(page).toHaveScreenshot(`home-${scheme}.png`, { fullPage: true });
    });
  });
}
