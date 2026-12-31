import { expect, test, type Page } from "@playwright/test";
import { testPassword } from "./local";

/**
 * Phase 5 pass, people's finding 3 (2026-12-27; AUDIT_LOG X5 "next round"): on a form, leaving a
 * field shows its error line, which pushed the bottom buttons down between mouse-down and mouse-up,
 * so one click on Save did nothing and a second click was needed. The shared form buttons now keep
 * the focus in the field on mouse-down, so one real mouse click saves (here: shows the error box).
 * Read only: the name is too long, so nothing is saved.
 */

const DANA = "dana.whitfield@grandriver.test";

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));
}

test("save click: one mouse click on Save with an invalid field shows the error box", async ({ page }) => {
  await signIn(page, DANA);
  await page.goto("/m/people/certifications/add");
  await page.getByLabel("Name").fill("W".repeat(61));
  // A real mouse click straight from the field (mouse-down, then mouse-up), not Enter.
  await page.getByRole("button", { name: "Save certification type" }).click();
  await expect(page.getByTestId("error-message")).toHaveText(
    "Fix these, then save again: Keep the name to 60 characters or fewer.",
    { timeout: 5_000 },
  );
});
