import { expect, test, type Page } from "@playwright/test";
import { api, resetDatabase, testPassword, tokenFor } from "./local";

/**
 * Manufacturing's screens (modules/manufacturing/SPEC.md "Screens", slice 6.3; manufacturing's note
 * 2026-12-31). On the seed's Pump cart PC-1 (supabase/seed/data/manufacturing.json):
 *   1. Dana adds a product (a new part "Tool tray TT-1"), a part to its bill and a step.
 *   2. Dana opens an order for 3 Pump carts: 13.5 m of tube (12 in stock) and 12 wheels (10 in stock)
 *      are needed, so TUBE-25 and WHEEL-125 are short. Start order warns ("Warning: Short: ..."),
 *      and Finish order is refused with the database's sentence for the first short part,
 *      "You can't finish this: TUBE-25 is short by 1.5."
 *   3. Tom (tech, no Welding) marks the Weld step of the seed's started order 5002 done and sees
 *      "Warning: Tom isn't certified for Welding." (a warning, never a block).
 *   4. Marcus (tech, no certifications switch) reads that step's warning as "Tom is missing a
 *      certification this step needs." (audit E1).
 *   5. From a fresh seed, Dana finishes 5002 with 2 of 3 steps not done: a dialog asks first
 *      ("Warning: 2 of 3 steps aren't done. ..."); Keep working leaves it Started, Finish order
 *      makes it Done (audit E7).
 * Changes the database: resets before and after, and before test 5.
 */

const DANA = "dana.whitfield@grandriver.test";
const TOM = "tom.kowalczyk@grandriver.test";
const MARCUS = "marcus.bell@grandriver.test";
const GR = "d1000000-0000-4000-8000-000000000000";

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
  const r = await api("/rest/v1/inventory_items?select=id", {
    method: "POST",
    bearer: await token(DANA),
    body: { client_id: GR, part_number: "TT-1", name: "Tool tray TT-1", unit: "each", cost_cents: 0, price_cents: 0 },
  });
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

test.describe.configure({ mode: "serial" });

test("Dana adds a product, a part to its bill and a step", async ({ page }) => {
  await signIn(page, DANA);
  await page.getByRole("link", { name: "Manufacturing", exact: true }).first().click();
  await expect(page.getByTestId("screen-mfg-products")).toBeVisible();
  await expect(page.getByTestId("mfg-product-row").filter({ hasText: "PC-1" }).first()).toBeVisible();

  await page.getByRole("button", { name: "Add product" }).or(page.getByRole("link", { name: "Add product" })).first().click();
  await expect(page.getByTestId("screen-mfg-product-new")).toBeVisible();
  const made = page.getByLabel("Part made here (required)");
  const tray = await made.locator("option", { hasText: "TT-1" }).getAttribute("value");
  await made.selectOption(tray ?? "");
  await page.getByRole("button", { name: "Save product" }).click();
  await expect(page.getByTestId("screen-mfg-product")).toBeVisible();

  await page.getByRole("tab", { name: "Bill of materials" }).click();
  await page.getByLabel("Part", { exact: true }).selectOption({ label: "BOLT-M10 · Bolt M10 x 30" });
  await page.getByLabel("Qty for one").fill("4");
  await page.getByRole("button", { name: "Add part to bill" }).click();
  await expect(page.getByTestId("mfg-bill-row").filter({ hasText: "BOLT-M10" })).toBeVisible();

  await page.getByRole("tab", { name: "Routing" }).click();
  await page.getByLabel("Step name").fill("Drill");
  await page.getByLabel("Set-up (min)").fill("5");
  await page.getByLabel("Run each (min)").fill("10");
  await page.getByRole("button", { name: "Add step" }).click();
  await expect(page.getByTestId("mfg-step-row").filter({ hasText: "Drill" })).toBeVisible();
});

test("Dana's order for 3 Pump carts is short of wheels: Start warns, Finish is refused", async ({ page }) => {
  await signIn(page, DANA);
  await page.goto("/m/manufacturing");
  await page.getByTestId("mfg-product-row").filter({ hasText: "Pump cart PC-1" }).getByRole("link").first().click();
  await expect(page.getByTestId("screen-mfg-product")).toBeVisible();
  await page.getByRole("button", { name: "New order" }).click();
  await page.getByLabel("Quantity (required)").fill("3");
  await page.getByRole("button", { name: "Save order" }).click();
  await expect(page.getByTestId("screen-mfg-order")).toBeVisible();

  await page.getByRole("tab", { name: "Material" }).click();
  const wheels = page.getByTestId("mfg-material-row").filter({ hasText: "WHEEL-125" });
  await expect(wheels.getByText("Short", { exact: true })).toBeVisible();

  await page.getByRole("button", { name: "Start order" }).click();
  await expect(page.getByTestId("mfg-order-warnings")).toContainText("Warning: Short: TUBE-25 needs 13.5, 12 in stock.");
  await expect(page.getByTestId("mfg-order-warnings")).toContainText("Warning: Short: WHEEL-125 needs 12, 10 in stock.");
  await expect(page.getByTestId("order-status")).toHaveText("Started");

  await page.getByRole("button", { name: "Finish order" }).click();
  await expect(page.getByText("You can't finish this: TUBE-25 is short by 1.5.")).toBeVisible();
  await expect(page.getByTestId("order-status")).toHaveText("Started");
});

test("Tom marks the Weld step done on order 5002 and is warned he isn't certified", async ({ page }) => {
  await signIn(page, TOM);
  await page.goto("/m/manufacturing/orders");
  await page.getByTestId("mfg-order-row").filter({ hasText: "5002" }).getByRole("link").first().click();
  await expect(page.getByTestId("screen-mfg-order")).toBeVisible();
  await page.getByRole("tab", { name: "Steps" }).click();
  await page.getByRole("button", { name: "Mark Weld done" }).click();
  await expect(page.getByTestId("mfg-order-warnings")).toContainText("Warning: Tom isn't certified for Welding.");
  await expect(page.getByTestId("mfg-order-step-row").filter({ hasText: "Weld" }).getByText("Done", { exact: true })).toBeVisible();
});

// Phase 6 audit E1 (manufacturing 2f7f724): a coworker without the certifications switch reads who
// has a gap, not which certification. After Tom's test above, Marcus (tech) opens order 5002.
test("Marcus sees Tom's Weld step with the hidden words, not the certification's name", async ({ page }) => {
  await signIn(page, MARCUS);
  await page.goto("/m/manufacturing/orders");
  await page.getByTestId("mfg-order-row").filter({ hasText: "5002" }).getByRole("link").first().click();
  await expect(page.getByTestId("screen-mfg-order")).toBeVisible();
  await page.getByRole("tab", { name: "Steps" }).click();
  const weld = page.getByTestId("mfg-order-step-row").filter({ hasText: "Weld" });
  await expect(weld.getByText("Done", { exact: true })).toBeVisible();
  await expect(weld).toContainText("Warning: Tom is missing a certification this step needs.");
  await expect(weld).not.toContainText("isn't certified");
});

// Phase 6 audit E7 (manufacturing 2f7f724): finishing with steps not done warns, never blocks. From
// the seed, order 5002 has Cut done and Weld and Assemble to do, and no part short.
test("Dana finishes order 5002 with 2 of 3 steps not done: she is asked first, then it's done", async ({ page }) => {
  test.setTimeout(240_000);
  await resetDatabase();
  await signIn(page, DANA);
  await page.goto("/m/manufacturing/orders");
  await page.getByTestId("mfg-order-row").filter({ hasText: "5002" }).getByRole("link").first().click();
  await expect(page.getByTestId("screen-mfg-order")).toBeVisible();
  await expect(page.getByTestId("order-status")).toHaveText("Started");

  const dialog = page.getByRole("dialog");
  await page.getByRole("button", { name: "Finish order" }).click();
  await expect(dialog.getByRole("heading", { name: "Finish production order 5002?" })).toBeVisible();
  await expect(dialog).toContainText(
    "Warning: 2 of 3 steps aren't done. Stock moves now: the parts come out and the made parts go in.",
  );
  await dialog.getByRole("button", { name: "Keep working" }).click();
  await expect(dialog).toHaveCount(0);
  await expect(page.getByTestId("order-status")).toHaveText("Started");

  await page.getByRole("button", { name: "Finish order" }).click();
  await dialog.getByRole("button", { name: "Finish order" }).click();
  await expect(dialog).toHaveCount(0);
  await expect(page.getByTestId("order-status")).toHaveText("Done");
});
