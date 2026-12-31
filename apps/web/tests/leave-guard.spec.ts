import { expect, test, type Page } from "@playwright/test";
import { testPassword } from "./local";

/**
 * Second exploratory pass #3 (GUI_Standards §10, "Leaving a form with unsaved changes asks
 * first"): on Add customer, after typing a name, a menu click and Back ask "Leave without saving?
 * Your changes will be lost." with Stay and Leave (the overseer's words, Derek's 2026-12-31
 * go-ahead); a reload gets the browser's own question. Stay keeps the typed name. Built once in
 * the shared FormPage, so every module's forms get it.
 * Read only: nothing is saved.
 */

const PRIYA = "priya.raman@grandriver.test";
const NAME = "Half-typed Dairy";

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));
}

async function typeName(page: Page) {
  const name = page.getByLabel("Customer name");
  await expect(name).toBeVisible({ timeout: 15_000 });
  // Real key presses, so the browser counts it as the person's own typing.
  await name.pressSequentially(NAME);
}

async function expectAsked(page: Page) {
  const dialog = page.getByRole("dialog");
  await expect(dialog).toBeVisible({ timeout: 5_000 });
  await expect(dialog.getByRole("heading")).toHaveText("Leave without saving?");
  await expect(dialog).toContainText("Your changes will be lost.");
  return dialog;
}

test.beforeEach(async ({ page }) => {
  await signIn(page, PRIYA);
});

test("leave guard: a menu click asks first; Stay keeps the name, Leave goes", async ({ page }) => {
  await page.goto("/customers/new");
  await typeName(page);
  await page.getByRole("navigation").getByRole("link", { name: "Jobs", exact: true }).click();
  let dialog = await expectAsked(page);
  await dialog.getByRole("button", { name: "Stay" }).click();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  await expect(page).toHaveURL(/\/customers\/new$/);
  await expect(page.getByLabel("Customer name")).toHaveValue(NAME);

  await page.getByRole("navigation").getByRole("link", { name: "Jobs", exact: true }).click();
  dialog = await expectAsked(page);
  await dialog.getByRole("button", { name: "Leave" }).click();
  await expect(page).toHaveURL(/\/m\/jobs$/, { timeout: 15_000 });
});

test("leave guard: Back asks first; Stay keeps the name, Leave goes back", async ({ page }) => {
  // Into the form from inside the app, as a person does: Back then stays inside the app.
  await page.goto("/customers");
  await page.getByRole("button", { name: "Add customer" }).click();
  await expect(page).toHaveURL(/\/customers\/new$/, { timeout: 15_000 });
  await typeName(page);
  await page.evaluate(() => history.back());
  let dialog = await expectAsked(page);
  await dialog.getByRole("button", { name: "Stay" }).click();
  await expect(page).toHaveURL(/\/customers\/new$/);
  await expect(page.getByLabel("Customer name")).toHaveValue(NAME);

  await page.evaluate(() => history.back());
  dialog = await expectAsked(page);
  await dialog.getByRole("button", { name: "Leave" }).click();
  await expect(page).toHaveURL(/\/customers$/, { timeout: 15_000 });
});

test("leave guard: a reload gets the browser's own question; staying keeps the name", async ({ page }) => {
  await page.goto("/customers/new");
  await typeName(page);
  const asked = page.waitForEvent("dialog", { timeout: 5_000 });
  void page.evaluate(() => location.reload()).catch(() => {});
  const d = await asked;
  expect(d.type()).toBe("beforeunload");
  await d.dismiss();
  await expect(page.getByLabel("Customer name")).toHaveValue(NAME);
});

test("leave guard: with nothing typed, the menu goes at once", async ({ page }) => {
  await page.goto("/customers/new");
  await expect(page.getByLabel("Customer name")).toBeVisible({ timeout: 15_000 });
  await page.getByRole("navigation").getByRole("link", { name: "Jobs", exact: true }).click();
  await expect(page).toHaveURL(/\/m\/jobs$/, { timeout: 15_000 });
  await expect(page.getByRole("dialog")).toHaveCount(0);
});
