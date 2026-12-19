/**
 * X9 (DECISIONS 2026-12-18): Forgot password with the email box empty says "Enter your email."
 * and sends nothing (no directory lookup, no reset request). It does not say a link was sent.
 */
import { expect, test } from "@playwright/test";

test("forgot password with no email says 'Enter your email.' and sends nothing", async ({ page }) => {
  await page.goto("/forgot-password");
  await expect(page.getByTestId("screen-forgot-password")).toBeVisible();

  const sent: string[] = [];
  page.on("request", (r) => {
    if (/\/(auth|rest|functions)\/v1\//.test(r.url())) sent.push(r.url());
  });

  await page.getByRole("button", { name: "Send reset link" }).click();
  await expect(page.getByTestId("error-message")).toHaveText("Enter your email.");
  await expect(page.getByText("If that email has an account, we sent a reset link.")).toHaveCount(0);

  // Spaces only count as empty too.
  await page.getByLabel("Email").fill("   ");
  await page.getByRole("button", { name: "Send reset link" }).click();
  await expect(page.getByTestId("error-message")).toHaveText("Enter your email.");
  await expect(page.getByText("If that email has an account, we sent a reset link.")).toHaveCount(0);

  await page.waitForTimeout(500);
  expect(sent).toEqual([]);
});
