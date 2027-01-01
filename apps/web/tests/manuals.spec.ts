import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { expect, test, type Page } from "@playwright/test";
import { REPO, resetDatabase, testPassword } from "./local";

/**
 * Manuals' screens (modules/manuals/SPEC.md "Screens", slice 6.1; manuals' note 2026-12-31), on the
 * seed's sample manuals (modules/manuals/service/sample/sample_manuals.json):
 *   1. Priya opens Manuals: the GR-200 Service Manual, ready, 3 pages. Its page 2 says 35 ft-lb.
 *   2. She searches "torque" (manuals' own search): one hit, the GR-200, page 2.
 *   3. She asks "What torque for the GR-200 head bolts?" (the AI service's fake model, POST
 *      /manuals/ask): "Torque the head bolts to 35 ft-lb.", cited "From: ..., page 2", and the
 *      cite opens that page.
 *   4. Olive (Other Shop) sees only her own H-10 manual; her Ask says AI help is off (AI is off for
 *      Other Shop), and searching the same question finds no pages.
 *   5. Dana adds a manual (the sample H-10 PDF under a new title): the converter reads it and the
 *      result says ready (data-status="ready"); it is in the list with its 1 page.
 * Changes the database (5 adds a manual): resets before and after.
 */

const DANA = "dana.whitfield@grandriver.test";
const PRIYA = "priya.raman@grandriver.test";
const OLIVE = "olive.other@othershop.test";
const GR200 = "Grand River Shop Compressor GR-200 Service Manual";
const TORQUE = "What torque for the GR-200 head bolts?";
const SAMPLE = resolve(REPO, "modules", "manuals", "service", "sample");

test.beforeAll(async () => {
  test.setTimeout(180_000);
  await resetDatabase();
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

async function openManuals(page: Page) {
  await page.getByRole("navigation", { name: "Menu" }).getByRole("link", { name: "Manuals", exact: true }).click();
  await expect(page.getByTestId("screen-manuals")).toBeVisible();
}

async function ask(page: Page, question: string) {
  const panel = page.getByTestId("manuals-ask");
  await panel.getByLabel("Your question").fill(question);
  await panel.getByRole("button", { name: "Ask" }).click();
  return panel.getByTestId("manuals-answer");
}

test.describe.configure({ mode: "serial" });

test("Priya opens the GR-200 manual: ready, 3 pages, page 2 says 35 ft-lb", async ({ page }) => {
  await signIn(page, PRIYA);
  await openManuals(page);
  const row = page.getByTestId("manual-row").filter({ hasText: GR200 });
  await expect(row).toHaveCount(1);
  await expect(page.getByTestId("manual-row")).toHaveCount(1); // Grand River's only manual
  await row.getByRole("link", { name: GR200 }).click();
  await expect(page.getByTestId("screen-manual")).toBeVisible();
  await expect(page.getByTestId("manual-pages").locator("[data-testid^='manual-page-']")).toHaveCount(3);
  await expect(page.getByTestId("manual-page-2")).toContainText("Torque the head bolts to 35 ft-lb.");
});

test("Priya searches 'torque': one hit, the GR-200, page 2", async ({ page }) => {
  await signIn(page, PRIYA);
  await openManuals(page);
  await page.getByLabel("Search the manuals' pages").fill("torque");
  await page.getByRole("button", { name: "Search", exact: true }).click();
  const hits = page.getByTestId("manual-hit");
  await expect(hits).toHaveCount(1);
  await expect(hits.first()).toContainText(GR200);
  await expect(hits.first()).toContainText("2");
});

test("Priya asks the torque question: 35 ft-lb, cited page 2, and the cite opens that page", async ({ page }) => {
  await signIn(page, PRIYA);
  await openManuals(page);
  const answer = await ask(page, TORQUE);
  await expect(answer).toContainText("Torque the head bolts to 35 ft-lb.", { timeout: 20_000 });
  const cite = answer.getByTestId("manuals-cite");
  await expect(cite).toHaveCount(1);
  await expect(cite).toHaveText(`From: ${GR200}, page 2`);
  await cite.click();
  await expect(page.getByTestId("screen-manual")).toBeVisible();
  await expect(page).toHaveURL(/\/m\/manuals\/[0-9a-f-]+\?page=2$/);
  await expect(page.getByTestId("manual-page-2")).toBeVisible();
});

// AI is off for Other Shop (the seed gives it no add-ons), so her Ask says so, as known-answer step 19
// found; manuals' own search is how she looks, and it finds none of Grand River's pages.
test("Olive sees only her own H-10 manual, and searching the torque question finds nothing", async ({ page }) => {
  await signIn(page, OLIVE);
  await openManuals(page);
  await expect(page.getByTestId("manual-row")).toHaveCount(1);
  await expect(page.getByTestId("manual-row").first()).toContainText("Harbour Hoist H-10 Service Manual");
  await expect(page.getByText(GR200)).toHaveCount(0);
  const answer = await ask(page, TORQUE);
  await expect(answer).toContainText("AI help isn't turned on for this business.", { timeout: 20_000 });
  await expect(answer.getByTestId("manuals-cite")).toHaveCount(0);
  await page.getByLabel("Search the manuals' pages").fill(TORQUE);
  await page.getByRole("button", { name: "Search", exact: true }).click();
  await expect(page.getByTestId("manuals-no-hits")).toHaveText("No pages match. Try other words.");
  await expect(page.getByTestId("manual-hit")).toHaveCount(0);
});

test("Dana adds a manual: the converter reads it, it says ready, and it is in the list", async ({ page }) => {
  test.setTimeout(120_000);
  await signIn(page, DANA);
  await openManuals(page);
  await page.getByRole("button", { name: "Add manual" }).click();
  await expect(page.getByTestId("screen-manuals-add")).toBeVisible();
  await page.getByLabel("Title").fill("Shop hoist H-10, second copy");
  await page.getByLabel("Make").fill("Harbour");
  await page.getByLabel("Model").fill("H-10");
  await page.getByLabel("PDF file").setInputFiles({
    name: "harbour_hoist_h10.pdf",
    mimeType: "application/pdf",
    buffer: readFileSync(resolve(SAMPLE, "harbour_hoist_h10.pdf")),
  });
  await page.getByRole("button", { name: "Add manual" }).click();
  const result = page.getByTestId("manuals-add-result");
  await expect(result).toHaveAttribute("data-status", "ready", { timeout: 60_000 });
  await expect(result).toContainText("Ready. Its pages can be searched now.");
  await page.getByRole("link", { name: "Back to manuals" }).or(page.getByRole("button", { name: "Back to manuals" })).first().click();
  const row = page.getByTestId("manual-row").filter({ hasText: "Shop hoist H-10, second copy" });
  await expect(row).toHaveCount(1);
  await expect(row).toContainText("1");
});
