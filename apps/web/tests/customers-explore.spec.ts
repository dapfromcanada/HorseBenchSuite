import { expect, test, type Page } from "@playwright/test";
// Placed here by shell from modules/customers/tests/e2e (customers 35bac4b, explore phase 5); the import is "./local" here.
import { testPassword } from "./local";

/**
 * customers' fix from the exploratory pass of 2026-12-27 (#14), written by customers for shell's
 * apps/web/tests: no customers list page puts a block inside a <p> (React: "<div> cannot be a
 * descendant of <p>"). The shared ListPage puts `intro` in a <p>; the search row goes in `search`.
 * Reads only: the seed's customers and vendors.
 */

const DANA = "dana.whitfield@grandriver.test";

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));
}

for (const [name, path, screen, row] of [
  ["Customers", "/customers", "screen-customers", "customer-row"],
  ["Vendors", "/settings/vendors", "screen-vendors", "vendor-row"],
] as const) {
  test(`#14: ${name} puts no block inside a <p>`, async ({ page }) => {
    const nesting: string[] = [];
    page.on("console", (m) => {
      if (/cannot be a descendant of|cannot contain a nested|validateDOMNesting/.test(m.text())) nesting.push(m.text());
    });
    await signIn(page, DANA);
    await page.goto(path);
    await page.getByTestId(screen).locator("input").first().waitFor();
    await page.getByTestId(row).first().waitFor();
    expect(nesting, "React's warning about a block inside a <p>").toEqual([]);
    expect(await page.locator("p div, p p, p input, p label").count(), "no block inside a <p>").toBe(0);
  });
}
