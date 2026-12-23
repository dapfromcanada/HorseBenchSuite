import { expect, test, type Page } from "@playwright/test";
// In apps/web/tests this is "./local".
import { api, resetDatabase, testPassword, tokenFor } from "../../../../apps/web/tests/local";

/**
 * Slice 5.4 part 2 (Derek approved 2026-12-21): the vendor on outside work.
 * Priya adds outside work order "Pour slab" on the form: Kind Outside, vendor Bayview Concrete,
 * cost $2,400, quote good until yesterday. Its page shows the vendor, the cost and the warning
 * "Bayview Concrete's quote was good until <yesterday>." A second outside work order with no
 * vendor warns "Pick the vendor for this outside work." Marcus (no see_cost) sees the vendor but
 * not the cost.
 * Changes the database: resets before and after.
 */

const PRIYA = "priya.raman@grandriver.test";
const MARCUS = "marcus.bell@grandriver.test";

test.beforeAll(() => resetDatabase());
test.afterAll(() => resetDatabase());

async function token(email: string): Promise<string> {
  try {
    return await tokenFor(email, testPassword());
  } catch (e) {
    if (!(e instanceof TypeError && e.message === "fetch failed")) throw e;
    return tokenFor(email, testPassword());
  }
}

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));
}

async function signOut(page: Page) {
  await page.context().clearCookies();
  await page.evaluate(() => window.localStorage.clear());
}

async function shot(page: Page, name: string) {
  if (process.env.HBS_SHOTS) await page.screenshot({ path: `${process.env.HBS_SHOTS}/${name}.png`, fullPage: true });
}

const today = () => new Date().toLocaleDateString("en-CA", { timeZone: "America/Toronto" });
const inDays = (n: number) => {
  const d = new Date(`${today()}T12:00:00`);
  d.setDate(d.getDate() + n);
  return d.toLocaleDateString("en-CA");
};

test("slice 5.4: the vendor, its cost (see_cost only) and the vendor warnings", async ({ page }) => {
  const priya = await token(PRIYA);
  const open = await api(`/rest/v1/jobs?status=eq.open&select=id,number&order=number&limit=1`, { bearer: priya });
  const job = (open.body as { id: string; number: number }[])[0];
  expect(job, JSON.stringify(open.body)).toBeTruthy();
  // The seed has Grand River's Bayview Concrete now: use it; add it only if it's missing (as our
  // side, local only).
  let vendor = await api(`/rest/v1/vendors?client_id=eq.d1000000-0000-4000-8000-000000000000&name=eq.Bayview%20Concrete&select=id`, { key: "service" });
  if (!(vendor.body as { id: string }[]).length) {
    vendor = await api(`/rest/v1/vendors?select=id`, {
      method: "POST", key: "service", body: { client_id: "d1000000-0000-4000-8000-000000000000", name: "Bayview Concrete", kind: "contractor" },
    });
  }
  expect(vendor.status, JSON.stringify(vendor.body)).toBeLessThan(300);
  expect((vendor.body as { id: string }[]).length, "Bayview Concrete").toBe(1);

  // The form: WO 2, outside, with its vendor, cost and good-until date.
  await signIn(page, PRIYA);
  await page.goto(`/m/jobs/job/${job.id}/work-orders/new`);
  await page.locator("#work-order-title").fill("Pour slab");
  await page.locator("#work-order-kind").selectOption("outside");
  await page.locator("#work-order-vendor").selectOption({ label: "Bayview Concrete" });
  await page.locator("#work-order-vendor-cost").fill("2400");
  await page.locator("#work-order-good-until").fill(inDays(-1));
  await page.locator("#work-order-vendor").scrollIntoViewIfNeeded();
  await shot(page, "vendors-work-order-form");
  await page.locator("#work-order-day").fill(inDays(5));
  await page.getByRole("button", { name: "Save work order" }).click();
  await page.waitForURL((u) => u.pathname === `/m/jobs/job/${job.id}`);

  // Its page: vendor, cost, good-until, and the warning.
  await page.goto(`/m/jobs/job/${job.id}/work-orders/2`);
  await expect(page.getByTestId("work-order-vendor")).toHaveText("Bayview Concrete", { timeout: 15_000 });
  await expect(page.getByTestId("work-order-vendor-cost")).toHaveText("$2,400.00");
  await expect(page.getByTestId("work-order-warnings")).toContainText(
    `Warning: Bayview Concrete's quote was good until ${inDays(-1)}.`,
  );
  await shot(page, "vendors-work-order");

  // WO 3: outside, no vendor yet.
  await page.goto(`/m/jobs/job/${job.id}/work-orders/new`);
  await page.locator("#work-order-title").fill("Crane lift");
  await page.locator("#work-order-kind").selectOption("outside");
  await page.getByRole("button", { name: "Save work order" }).click();
  await page.waitForURL((u) => u.pathname === `/m/jobs/job/${job.id}`);
  await page.goto(`/m/jobs/job/${job.id}/work-orders/3`);
  await expect(page.getByTestId("work-order-vendor")).toHaveText("None yet", { timeout: 15_000 });
  await expect(page.getByTestId("work-order-warnings")).toContainText("Warning: Pick the vendor for this outside work.");

  // Marcus: the vendor, not the cost.
  await signOut(page);
  await signIn(page, MARCUS);
  await page.goto(`/m/jobs/job/${job.id}/work-orders/2`);
  await expect(page.getByTestId("work-order-vendor")).toHaveText("Bayview Concrete", { timeout: 15_000 });
  await expect(page.getByTestId("work-order-vendor-cost")).toHaveCount(0);
});
