import { expect, test, type Page } from "@playwright/test";
// In apps/web/tests this is "./local".
import { api, GRAND_RIVER_ID, PEOPLE, testPassword } from "../../../../apps/web/tests/local";

/**
 * Second exploratory pass (2026-12-31) #1, #5, #12, #14 and #16, written by money for shell's
 * apps/web/tests (the "e2e" project); words approved by the overseer. The first test adds one quote.
 */

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page.getByTestId("screen-home")).toBeVisible();
}

type Quote = { id: string; number: number; title: string; good_until: string | null };
async function quotes(filter = ""): Promise<Quote[]> {
  const r = await api(`/rest/v1/money_quotes?select=id,number,title,good_until&client_id=eq.${GRAND_RIVER_ID}${filter}`, { key: "service" });
  return r.body as Quote[];
}
const quote = async (number: number) => (await quotes(`&number=eq.${number}`))[0]!;

/** Nothing on the page is wider than the window. */
async function expectNoSideways(page: Page) {
  await expect.poll(() => page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth)).toBeLessThanOrEqual(0);
}

test("#1, #5: a price or title past its limit is caught on the form; a long word wraps", async ({ page, browser }) => {
  await signIn(page, PEOPLE.priya.email);
  const before = (await quotes()).length;
  await page.goto("/m/money/quotes/new");
  await page.locator("#quote-customer").selectOption({ index: 1 });
  await expect(page.locator("#quote-site option")).not.toHaveCount(1);
  await page.locator("#quote-site").selectOption({ index: 1 });
  await page.locator("#quote-title").fill("W".repeat(121));
  await page.locator("#quote-price").fill("99999999999");
  await page.getByRole("button", { name: "Save quote" }).click();
  await expect(page.getByTestId("screen-quote-form")).toContainText("Enter an amount up to 999,999.99.");
  await expect(page.getByTestId("screen-quote-form")).toContainText("Keep the title to 120 characters or fewer.");
  expect((await quotes()).length).toBe(before);

  const title = "W".repeat(120);
  await page.locator("#quote-title").fill(title);
  await page.locator("#quote-price").fill("999999.99");
  await page.getByRole("button", { name: "Save quote" }).click();
  await expect(page.getByTestId("screen-quote")).toContainText("$999,999.99");
  await expect(page.getByRole("heading", { level: 1 })).toContainText(title);
  expect((await quotes()).length).toBe(before + 1);
  await expectNoSideways(page);
  const quotePage = page.url();
  await page.goto("/m/money/quotes");
  await expect(page.getByTestId("quote-row").filter({ hasText: title })).toBeVisible();
  await expectNoSideways(page);

  // The phone has its own layout (cards), chosen by touch.
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: true });
  const phone = await ctx.newPage();
  await signIn(phone, PEOPLE.priya.email);
  await phone.goto("/m/money/quotes");
  await expect(phone.getByTestId("quote-card").filter({ hasText: title })).toBeVisible();
  await expectNoSideways(phone);
  await phone.goto(quotePage);
  await expect(phone.getByRole("heading", { level: 1 })).toContainText(title);
  await expectNoSideways(phone);
  await ctx.close();
});

test("#14: Make job says the permits too", async ({ page }) => {
  await signIn(page, PEOPLE.priya.email);
  await page.goto(`/m/money/quotes/${(await quote(1004)).id}`);
  await page.getByRole("button", { name: "Make job" }).click();
  await expect(page.getByText("The job gets 2 work orders, open, with no day yet, and 1 permit, needed.")).toBeVisible();
});

test("#12, #16: a printed quote's total is before tax, and the browser title is the heading", async ({ page }) => {
  await signIn(page, PEOPLE.priya.email);
  await page.goto(`/m/money/quotes/${(await quote(1004)).id}/print`);
  await expect(page.getByTestId("print-quote-total")).toHaveText(/^Total before tax\s*\$9,030\.00$/);
  await expect(page.getByTestId("print-quote-tax")).toHaveText("HST is added on the invoice.");
  await expect(page.getByTestId("print-quote-good-until")).toHaveCount(0);
  await expect(page).toHaveTitle("Quote Q-1004");
  await page.getByRole("button", { name: "Back to quote" }).click();
  await expect(page.getByTestId("screen-quote")).toBeVisible();
  await expect(page).toHaveTitle("HorseBenchSuite");

  const dated = (await quotes("&good_until=not.is.null"))[0]!;
  await page.goto(`/m/money/quotes/${dated.id}/print`);
  await expect(page.getByTestId("print-quote-good-until")).toHaveText(/^Good until \w{3}\.? \d{1,2}, \d{4}$/);
});

test("#16: a printed invoice's browser title is its heading", async ({ page }) => {
  await signIn(page, PEOPLE.priya.email);
  const r = await api(`/rest/v1/money_invoices?select=id&client_id=eq.${GRAND_RIVER_ID}&number=eq.2325`, { key: "service" });
  await page.goto(`/m/money/invoice/${(r.body as { id: string }[])[0]!.id}/print`);
  await expect(page.getByTestId("screen-invoice-print")).toBeVisible();
  await expect(page).toHaveTitle("Invoice 2325");
});
