/**
 * Slice 5.4 (the overseer's choice B, 2026-12-21): Settings is a menu item, last, for an admin or
 * someone with `vendors`; its page lists only the links that person may use. Vendors is customers'
 * screen at /settings/vendors (customers' mail 2026-12-21). A tech without `vendors` has no Settings
 * item; /settings tells them "Only an admin can change settings." (explore phase 5 #19, 2026-12-27)
 * and /settings/vendors sends them Home. Doesn't change the database.
 */
import { expect, test, type Page } from "@playwright/test";
import { PEOPLE, testPassword } from "./local";

const TOM = "tom.kowalczyk@grandriver.test";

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
  return (await page.getByRole("navigation", { name: "Menu" }).getByRole("link").allInnerTexts()).map((t) => t.trim());
}

/** The Settings page's links, in order. */
async function settingsLinks(page: Page): Promise<string[]> {
  await expect(page.getByTestId("screen-settings")).toBeVisible();
  return (await page.getByTestId("screen-settings").getByRole("link").allInnerTexts()).map((t) => t.trim());
}

test("an admin's Settings: last in the menu, with Vendors, Permissions and Work orders", async ({ page }) => {
  await signIn(page, PEOPLE.dana.email);
  await expect.poll(() => menuWords(page)).toContain("Settings");
  expect((await menuWords(page)).at(-1)).toBe("Settings");
  await page.getByRole("navigation", { name: "Menu" }).getByRole("link", { name: "Settings" }).click();
  expect(await settingsLinks(page)).toEqual(["Vendors", "Permissions", "Work orders"]);
  await page.getByTestId("settings-vendors-link").click();
  await expect(page.getByTestId("screen-vendors")).toBeVisible();
  await expect(page.getByText("Bayview Concrete")).toBeVisible();
  await signOut(page);
});

test("the office's Settings has Vendors only", async ({ page }) => {
  await signIn(page, PEOPLE.priya.email);
  await expect.poll(() => menuWords(page)).toContain("Settings");
  await page.getByRole("navigation", { name: "Menu" }).getByRole("link", { name: "Settings" }).click();
  expect(await settingsLinks(page)).toEqual(["Vendors"]);
  await page.getByTestId("settings-vendors-link").click();
  await expect(page.getByTestId("screen-vendors")).toBeVisible();
  await signOut(page);
});

test("a tech without `vendors` has no Settings item; /settings says why, the Vendors addresses send them Home", async ({ page }) => {
  await signIn(page, TOM);
  // Give the database time to answer (foundation_caller_can): the item must stay away after it does.
  await page.waitForLoadState("networkidle");
  expect(await menuWords(page)).not.toContain("Settings");
  // Explore phase 5 #19 (words approved by the overseer 2026-12-27): no silent jump Home.
  await page.goto("/settings");
  const refused = page.getByTestId("screen-settings-refused");
  await expect(refused).toContainText("Only an admin can change settings.");
  await expect(refused.getByRole("link", { name: "Home" })).toBeVisible();
  await expect(page.getByTestId("screen-settings")).toHaveCount(0);
  for (const path of ["/settings/vendors", "/settings/vendors/new"]) {
    await page.goto(path);
    await expect(page.getByTestId("screen-home")).toBeVisible();
    await expect(page.getByTestId("screen-vendors")).toHaveCount(0);
    await expect(page.getByTestId("screen-vendor-form")).toHaveCount(0);
  }
  await signOut(page);
});
