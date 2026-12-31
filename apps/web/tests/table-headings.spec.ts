import { expect, test, type Page } from "@playwright/test";
import { api, resetDatabase, testPassword, tokenFor } from "./local";

/**
 * Phase 5 pass (AUDIT_LOG X5 "next round"): a certification type named with 60 letters and no
 * spaces ran off the screen as a Training matrix column heading. ListTable's headings now break
 * long words, so the heading and the table stay on the screen.
 * Changes the database (adds one certification type): resets before and after.
 */

const DANA = "dana.whitfield@grandriver.test";
const LONG = "W".repeat(60);

async function token(email: string): Promise<string> {
  try {
    return await tokenFor(email, testPassword());
  } catch (e) {
    if (!(e instanceof TypeError && e.message === "fetch failed")) throw e;
    return tokenFor(email, testPassword());
  }
}

test.beforeAll(async () => {
  test.setTimeout(180_000);
  await resetDatabase();
  const r = await api("/rest/v1/certification_kinds", { method: "POST", bearer: await token(DANA), body: { name: LONG } });
  expect(r.status, JSON.stringify(r.body)).toBeLessThan(300);
});
test.afterAll(async () => {
  test.setTimeout(180_000);
  await resetDatabase();
});

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));
}

test("table headings: a 60-letter certification type heading wraps and stays on the screen", async ({ page }) => {
  await signIn(page, DANA);
  await page.goto("/m/people/matrix");
  const heading = page.getByRole("columnheader", { name: LONG });
  await expect(heading).toBeVisible({ timeout: 15_000 });
  const width = page.viewportSize()!.width;
  const box = (await heading.boundingBox())!;
  expect(box.x + box.width, "the heading's right edge").toBeLessThanOrEqual(width);
  const table = (await page.locator("table").first().boundingBox())!;
  expect(table.x + table.width, "the table's right edge").toBeLessThanOrEqual(width);
  expect(await page.evaluate(() => document.documentElement.scrollWidth), "the page's width").toBeLessThanOrEqual(width);
});
