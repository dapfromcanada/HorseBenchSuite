import { expect, test, type Page } from "@playwright/test";
// Placed here by shell from modules/people/tests/e2e (people c3399e8, explore phase 5); the import is "./local" here.
import { resetDatabase, testPassword } from "./local";

/**
 * people's fixes from the exploratory pass of 2026-12-27, written by people for shell's
 * apps/web/tests (the "field" project):
 *   #5   a certification type's name is 60 characters at most, and 60 fit on the screen;
 *   #14  no people list page puts a block inside a <p> (React: "<div> cannot be a descendant of <p>");
 *   #20  Cancel invite, then Back: "This invite was cancelled."
 * The steps change the database, so the file resets it before and after itself.
 */

test.beforeAll(() => resetDatabase());
test.afterAll(() => resetDatabase());

const DANA = "dana.whitfield@grandriver.test";
const LONGEST = "W".repeat(60);

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));
}

/** How many pixels the page runs past the screen's edge. */
const tooWide = (page: Page) =>
  page.evaluate(() => {
    const m = document.querySelector("main") ?? document.documentElement;
    return Math.max(m.scrollWidth - m.clientWidth, document.documentElement.scrollWidth - window.innerWidth);
  });

for (const [name, path, screen] of [
  ["People", "/m/people", "screen-people"],
  ["Certification types", "/m/people/certifications", "screen-kinds"],
  ["Training matrix", "/m/people/matrix", "screen-matrix"],
] as const) {
  test(`#14: ${name} puts no block inside a <p>`, async ({ page }) => {
    const nesting: string[] = [];
    page.on("console", (m) => {
      if (/cannot be a descendant of|cannot contain a nested|validateDOMNesting/.test(m.text())) nesting.push(m.text());
    });
    await signIn(page, DANA);
    await page.goto(path);
    await page.getByTestId(screen).locator("input").first().waitFor();
    await page.getByTestId(screen).locator("tbody tr").first().waitFor();
    expect(nesting, "React's warning about a block inside a <p>").toEqual([]);
    expect(await page.locator("p div, p p, p input").count(), "no block inside a <p>").toBe(0);
  });
}

test("#14: Certification types, with Saved showing", async ({ page }) => {
  await signIn(page, DANA);
  await page.goto("/m/people/certifications");
  await page.getByRole("button", { name: "Archive" }).first().click();
  await expect(page.getByText("Saved.", { exact: true })).toBeVisible();
  expect(await page.locator("p div, p p, span p").count(), "no block inside a <p> or <span>").toBe(0);
});

test("#5: 61 characters are refused in plain words; 60 save and fit the screen", async ({ page }) => {
  await signIn(page, DANA);
  await page.goto("/m/people/certifications/add");
  await page.getByLabel("Name").fill("W".repeat(61));
  // Enter, not a click: leaving the field shows its error line, which moves Save from under the mouse.
  await page.getByLabel("Name").press("Enter");
  await expect(page.getByTestId("error-message")).toHaveText(
    "Fix these, then save again: Keep the name to 60 characters or fewer.",
  );
  await page.getByLabel("Name").fill(LONGEST);
  await page.getByRole("button", { name: "Save certification type" }).click();
  await expect(page.getByTestId("screen-kinds").getByText(LONGEST)).toBeVisible();
  expect(await tooWide(page), "pixels past the screen's edge, desktop").toBeLessThanOrEqual(0);
});

test("#5: 60 characters fit a phone", async ({ browser }) => {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: true });
  const page = await ctx.newPage();
  const name = "M".repeat(60);
  await signIn(page, DANA);
  await page.goto("/m/people/certifications/add");
  await page.getByLabel("Name").fill(name);
  await page.getByRole("button", { name: "Save certification type" }).click();
  await expect(page.getByTestId("screen-kinds").getByText(name)).toBeVisible();
  expect(await tooWide(page), "pixels past the screen's edge, phone").toBeLessThanOrEqual(0);
  await ctx.close();
});

test("#5: a 60-character certification fits a person's page", async ({ page }) => {
  const kind = "K".repeat(60);
  await page.route("**/rest/v1/certification_kinds*", async (route) => {
    const real = await route.fetch();
    const rows = (await real.json()) as Array<{ name: string }>;
    await route.fulfill({ response: real, json: rows.map((k) => (k.name === "CNC mill" ? { ...k, name: kind } : k)) });
  });
  await signIn(page, DANA);
  await page.goto("/m/people/person/d1000000-0000-4000-8000-000000000003");
  await expect(page.getByText(kind, { exact: true })).toBeVisible();
  expect(await tooWide(page), "pixels past the screen's edge").toBeLessThanOrEqual(0);
});
/**
 * The local test database has no invite settings ("Inviting isn't set up on this server."), so this
 * one stands in for invite-user's answer and for the invited person's row, which is gone once the
 * invite is cancelled. The real cancel is foundation's own test.
 */
test("#20: Cancel invite, then Back: this invite was cancelled", async ({ page }) => {
  const DUP = { id: "d1000000-0000-4000-8000-0000000000dd", full_name: "Test Dup", role: "tech", status: "invited" };
  let cancelled = false;
  await page.route("**/rest/v1/foundation_user_v1*", async (route) => {
    const real = await route.fetch();
    const rows: unknown = await real.json();
    await route.fulfill({ response: real, json: Array.isArray(rows) && !cancelled ? [...rows, DUP] : rows });
  });
  await page.route("**/functions/v1/invite-user", async (route) => {
    expect(route.request().postDataJSON()).toEqual({ cancel: true, user_id: DUP.id });
    cancelled = true;
    await route.fulfill({ json: { ok: true, cancelled: true, user_id: DUP.id } });
  });
  await signIn(page, DANA);
  await page.goto("/m/people");
  await page.getByRole("link", { name: "Test Dup" }).click();
  await page.getByRole("button", { name: "Cancel invite" }).click();
  await page.getByRole("dialog").getByRole("button", { name: "Cancel invite" }).click();
  await expect(page.getByTestId("people-notice")).toHaveText("Test Dup's invite is cancelled. You can invite the right email now.");
  await page.goBack();
  await expect(page.getByTestId("screen-person")).toContainText("This invite was cancelled.");
  await expect(page.getByText("This person isn't in your business.")).toHaveCount(0);
});
