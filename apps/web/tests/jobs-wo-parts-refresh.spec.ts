import { expect, test, type Page } from "@playwright/test";
// Placed here by shell from modules/jobs/tests/e2e (jobs 1af6726, explore phase 5 #6); the import is "./local" here.
import { api, resetDatabase, testPassword, tokenFor } from "./local";

/**
 * Explore phase 5 #6 (inventory's note 2026-12-27): on a work order's Parts tab, putting more of a
 * part than the shelf holds saves, and the page refreshes quietly: the Parts tab stays selected and
 * inventory's sentence "Saved. Count this part: ..." shows (shelf-note). Before, the page reloaded,
 * went back to Details and the sentence was lost.
 * Seed facts: job 1347 (Grand River) has work order 1; BRG-22212 has 2 on the shelf at Shop.
 * Changes the database: resets before and after.
 */

const DANA = "dana.whitfield@grandriver.test";

test.beforeAll(async () => {
  test.setTimeout(180_000);
  await resetDatabase();
});
test.afterAll(() => resetDatabase());

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));
}

async function shot(page: Page, name: string) {
  if (process.env.HBS_SHOTS) await page.screenshot({ path: `${process.env.HBS_SHOTS}/${name}.png`, fullPage: true });
}

test("explore #6: Parts tab stays, and shows the shelf sentence after a short-shelf save", async ({ page }) => {
  const dana = await tokenFor(DANA, testPassword());
  const r = await api("/rest/v1/jobs?number=eq.1347&client_id=eq.d1000000-0000-4000-8000-000000000000&select=id", { bearer: dana });
  const job = (r.body as { id: string }[])[0];
  expect(job, JSON.stringify(r.body)).toBeTruthy();

  await signIn(page, DANA);
  await page.goto(`/m/jobs/job/${job.id}/work-orders/1`);
  const partsTab = page.getByRole("tab", { name: "Parts", exact: true });
  await partsTab.click({ timeout: 15_000 });
  await page.getByTestId("wo-parts-put").click();

  const dialog = page.getByTestId("wo-parts-dialog");
  const value = await dialog.locator("#wo-part option", { hasText: /^BRG-22212,/ }).getAttribute("value");
  expect(value, "BRG-22212 is in the Part list").toBeTruthy();
  await dialog.locator("#wo-part").selectOption(value!);
  await dialog.getByLabel(/^Quantity/).fill("5");
  await dialog.getByLabel("From").selectOption({ label: "Shop" });
  await page.getByRole("dialog").getByRole("button", { name: "Add part" }).click();

  await expect(page.getByTestId("shelf-note")).toContainText("Saved. Count this part:", { timeout: 15_000 });
  await expect(partsTab).toHaveAttribute("aria-selected", "true");
  await expect(page.getByTestId("wo-parts-row").filter({ hasText: "BRG-22212" })).toHaveCount(1);
  await shot(page, "explore-p5-wo-parts-shelf-note");
});
