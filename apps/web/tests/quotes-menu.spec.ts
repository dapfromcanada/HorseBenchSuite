import { expect, test, type Page } from "@playwright/test";
import { GRAND_RIVER_ID, PEOPLE, setQuotesRequired, testPassword } from "./local";

/**
 * Slice 5.5 (Derek 2026-12-21; money's routes note 2026-12-21): Money -> Quotes in the menu.
 * - It shows right after Money for someone with `quotes` (an admin, the office) while the business
 *   has "Quotes required" on (the default), and opens money's Quotes list. On a quote's pages
 *   Quotes is where you are, not Money.
 * - A tech (no `quotes`, no Money) has none.
 * - With "Quotes required" off it shows for nobody, and the Jobs page offers Add job again; on,
 *   the Jobs page offers New quote.
 * The setting is put back on after (it is on in the seed).
 */

const TOM = "tom.kowalczyk@grandriver.test";
const menu = (page: Page) => page.getByRole("navigation", { name: "Menu" });

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page.getByTestId("screen-home")).toBeVisible();
}

async function signOut(page: Page) {
  await page.goto("/");
  await page.getByRole("button", { name: "Sign out" }).click();
  await expect(page.getByTestId("screen-sign-in")).toBeVisible();
}

async function menuWords(page: Page): Promise<string[]> {
  return (await menu(page).getByRole("link").allInnerTexts()).map((t) => t.trim());
}

/** Quotes right after Money; it waits for the database's answer before reading the menu. */
async function expectQuotesAfterMoney(page: Page) {
  await expect(menu(page).getByRole("link", { name: "Quotes", exact: true })).toBeVisible();
  const words = await menuWords(page);
  expect(words.indexOf("Quotes")).toBe(words.indexOf("Money") + 1);
}

test("an admin and the office have Money -> Quotes; it opens the Quotes list; a tech has none", async ({ page }) => {
  for (const email of [PEOPLE.dana.email, PEOPLE.priya.email]) {
    await signIn(page, email);
    await expectQuotesAfterMoney(page);
    await menu(page).getByRole("link", { name: "Quotes", exact: true }).click();
    await expect(page).toHaveURL(/\/m\/money\/quotes$/);
    await expect(page.getByTestId("screen-quotes")).toBeVisible();
    // The closest item is where you are: Quotes, not Money as well.
    await expect(menu(page).getByRole("link", { name: "Quotes", exact: true })).toHaveAttribute("aria-current", "page");
    await expect(menu(page).getByRole("link", { name: "Money", exact: true })).not.toHaveAttribute("aria-current", "page");
    // An invoice address is still Money.
    await menu(page).getByRole("link", { name: "Money", exact: true }).click();
    await expect(page.getByTestId("screen-invoices")).toBeVisible();
    await expect(menu(page).getByRole("link", { name: "Money", exact: true })).toHaveAttribute("aria-current", "page");
    await expect(menu(page).getByRole("link", { name: "Quotes", exact: true })).not.toHaveAttribute("aria-current", "page");
    // The Jobs page offers New quote, not Add job (jobs' screen).
    await page.goto("/m/jobs");
    await expect(page.getByTestId("jobs-new-quote")).toBeVisible();
    await expect(page.getByRole("button", { name: "Add job" })).toHaveCount(0);
    await signOut(page);
  }

  await signIn(page, TOM);
  await expect(menu(page).getByRole("link", { name: "Jobs", exact: true })).toBeVisible();
  const words = await menuWords(page);
  expect(words).not.toContain("Money");
  expect(words).not.toContain("Quotes");
  await signOut(page);
});

test("with Quotes required off, nobody has Quotes and the Jobs page offers Add job", async ({ page }) => {
  await setQuotesRequired(GRAND_RIVER_ID, false);
  try {
    for (const email of [PEOPLE.dana.email, PEOPLE.priya.email]) {
      await signIn(page, email);
      await page.goto("/m/jobs");
      await expect(page.getByRole("button", { name: "Add job" })).toBeVisible();
      await expect(page.getByTestId("jobs-new-quote")).toHaveCount(0);
      // By now the menu has the database's answer.
      const words = await menuWords(page);
      expect(words).toContain("Money");
      expect(words).not.toContain("Quotes");
      await signOut(page);
    }
  } finally {
    await setQuotesRequired(GRAND_RIVER_ID, true);
  }
});
