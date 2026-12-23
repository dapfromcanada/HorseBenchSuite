import { expect, test, type Page } from "@playwright/test";
import { PEOPLE, testPassword } from "./local";

/**
 * Slice 5.7 (Derek 2026-12-23, oversight/SPEC_DRAFT_5_7_to_buy.md "Inventory -> To buy (new menu
 * item, with `buy`)"): Parts -> To buy in the menu.
 * - It shows right after Parts for someone with `buy` (an admin, the office: the defaults) and
 *   opens inventory's To buy page (/m/inventory/buy). There, To buy is where you are, not Parts.
 * - A tech (no `buy`) has Parts but no To buy.
 * - Other Shop has the inventory add-on off: no Parts, so no To buy either.
 * Doesn't change the database.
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

test("an admin and the office have Parts -> To buy; it opens the To buy page", async ({ page }) => {
  for (const email of [PEOPLE.dana.email, PEOPLE.priya.email]) {
    await signIn(page, email);
    await expect(menu(page).getByRole("link", { name: "To buy", exact: true })).toBeVisible();
    const words = await menuWords(page);
    expect(words.indexOf("To buy")).toBe(words.indexOf("Parts") + 1);
    await menu(page).getByRole("link", { name: "To buy", exact: true }).click();
    await expect(page).toHaveURL(/\/m\/inventory\/buy$/);
    await expect(page.getByTestId("screen-to-buy")).toBeVisible();
    // The closest item is where you are: To buy, not Parts as well.
    await expect(menu(page).getByRole("link", { name: "To buy", exact: true })).toHaveAttribute("aria-current", "page");
    await expect(menu(page).getByRole("link", { name: "Parts", exact: true })).not.toHaveAttribute("aria-current", "page");
    await signOut(page);
  }
});

test("a tech has Parts but no To buy; Other Shop (no Parts) has neither", async ({ page }) => {
  await signIn(page, TOM);
  await expect(menu(page).getByRole("link", { name: "Parts", exact: true })).toBeVisible();
  // By the time the Parts list has loaded, the menu has the database's answer.
  await menu(page).getByRole("link", { name: "Parts", exact: true }).click();
  await expect(page.getByTestId("screen-parts")).toBeVisible();
  expect(await menuWords(page)).not.toContain("To buy");
  await signOut(page);

  await signIn(page, PEOPLE.olive.email);
  await expect(menu(page).getByRole("link", { name: "Jobs", exact: true })).toBeVisible();
  const words = await menuWords(page);
  expect(words).not.toContain("Parts");
  expect(words).not.toContain("To buy");
  await signOut(page);
});
