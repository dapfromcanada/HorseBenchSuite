import { expect, test, type Page } from "@playwright/test";
import { api, resetDatabase, testPassword, tokenFor } from "./local";

/**
 * Exploratory pass E10 (customers' note 2026-12-12): a customer name of 100 letters with no spaces
 * ran off the right edge where shell's shared pieces draw it: DetailPage's title and facts, and
 * ListCard's title on a phone. Those now break long words. Also (people's note 2026-12-27, point 2):
 * ListPage's intro is a block, so a page can put a search box or tick boxes in it without React's
 * "<div> cannot be a descendant of <p>".
 * Changes the database (adds one customer): resets before and after.
 */

const DANA = "dana.whitfield@grandriver.test";
const LONG = "A".repeat(100);
let customerId = "";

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
  const r = await api("/rest/v1/rpc/customers_add_customer", {
    method: "POST",
    bearer: await token(DANA),
    body: {
      name: LONG, contact_name: "B".repeat(60), phone: null, email: null, notes: null,
      site_name: "Main yard", street: null, city: null, province: null, postal_code: null, site_notes: null,
    },
  });
  expect(r.status, JSON.stringify(r.body)).toBeLessThan(300);
  customerId = r.body as string;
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

/** How many pixels the page runs past the screen's edge. */
const tooWide = (page: Page) =>
  page.evaluate(() => {
    const m = document.querySelector("main") ?? document.documentElement;
    return Math.max(m.scrollWidth - m.clientWidth, document.documentElement.scrollWidth - window.innerWidth);
  });

test("long names: a 100-letter customer fits the Customers list and the Customer page", async ({ page }) => {
  await signIn(page, DANA);
  await page.goto("/customers");
  await page.getByRole("searchbox").fill("AAAAAAAAAA");
  await expect(page.getByRole("link", { name: LONG })).toBeVisible({ timeout: 15_000 });
  expect(await tooWide(page), "pixels past the edge, Customers").toBeLessThanOrEqual(0);

  await page.goto(`/customers/${customerId}`);
  await expect(page.getByRole("heading", { level: 1, name: LONG })).toBeVisible({ timeout: 15_000 });
  expect(await tooWide(page), "pixels past the edge, Customer page").toBeLessThanOrEqual(0);
});

test("long names: a 100-letter customer fits a phone, list card and Customer page", async ({ browser }) => {
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: true });
  const page = await ctx.newPage();
  await signIn(page, DANA);
  await page.goto("/customers");
  await page.getByRole("searchbox").fill("AAAAAAAAAA");
  await expect(page.getByText(LONG).first()).toBeVisible({ timeout: 15_000 });
  expect(await tooWide(page), "pixels past the edge, phone list").toBeLessThanOrEqual(0);

  await page.goto(`/customers/${customerId}`);
  await expect(page.getByRole("heading", { level: 1, name: LONG })).toBeVisible({ timeout: 15_000 });
  expect(await tooWide(page), "pixels past the edge, phone Customer page").toBeLessThanOrEqual(0);
  await ctx.close();
});

test("list intro: ListPage's intro is a block that can hold a search box or tick boxes", async ({ page }) => {
  await signIn(page, DANA);
  await page.goto("/setup");
  const intro = page.getByText("Finish each step in order.", { exact: false }).first();
  await expect(intro).toBeVisible({ timeout: 15_000 });
  expect(await intro.evaluate((el) => el.tagName)).toBe("DIV");
});
