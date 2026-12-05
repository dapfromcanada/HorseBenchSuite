/**
 * Screenshot tests (GUI_Standards.md §12): Sign in, Forgot password, Set password, Home, Setup and
 * Business details (both as Dana, the admin); people's People, Person (Tom), Add certification and
 * Training matrix, and customers' Customers, Customer (Paris Plains Dairy), Add customer and
 * Import customers with a bad row (as Priya, office), in
 * light and dark, on the desktop, tablet and phone projects. Each compares to its approved
 * image in screens.spec.ts-snapshots/. A difference fails. Update images only on purpose.
 *
 * The seed's dates move with the day it loads (issued and expiry dates are offsets from the seed
 * day), so shown dates ("Nov 30, 2026") are masked; "Expires in 7 days" and the like are not.
 */
import { expect, test, type Page } from "@playwright/test";
import { api, PEOPLE, recoveryLink, testPassword } from "./local";

const TOM_ID = "d1000000-0000-4000-8000-000000000005";

/** Dates as the app shows them (GUI_Standards §10), e.g. "Nov 30, 2026". */
function dates(page: Page) {
  return [page.getByText(/\b[A-Z][a-z]{2} \d{1,2}, \d{4}\b/)];
}

async function customerId(name: string): Promise<string> {
  const r = await api(`/rest/v1/customers?select=id&name=eq.${encodeURIComponent(name)}`, { key: "service" });
  const rows = r.body as { id: string }[];
  expect(rows).toHaveLength(1);
  return rows[0]!.id;
}

const BAD_IMPORT = [
  "Customer,Contact,Phone,Email,Notes,Site,Street,City,Province,Postal code,Site notes",
  "Sample Farm,Sam Sample,519-555-0111,,,Main barn,1 Sample Rd,Paris,ON,N3L 0A1,",
  "Sample Farm,,,,,Back field,1 Sample Rd,Paris,ON,XYZ,",
].join("\r\n");

const SCHEMES = ["light", "dark"] as const;

async function settle(page: Page, screen: string) {
  await expect(page.getByTestId(screen)).toBeVisible();
  // Decided by touch, not size (§6): the touch projects must get the touch layout.
  const touch = test.info().project.name !== "screens-desktop";
  await expect(page.locator("[data-layout]")).toHaveAttribute("data-layout", touch ? "touch" : "desktop");
  await page.evaluate(() => document.fonts.ready);
}

async function signInAs(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page.getByTestId("screen-home")).toBeVisible();
}

for (const scheme of SCHEMES) {
  test.describe(`${scheme}`, () => {
    test.use({ colorScheme: scheme });

    test(`sign in (${scheme})`, async ({ page }) => {
      await page.goto("/sign-in");
      await settle(page, "screen-sign-in");
      await expect(page.getByRole("link", { name: /create account/i })).toHaveCount(0);
      await expect(page).toHaveScreenshot(`sign-in-${scheme}.png`, { fullPage: true });
    });

    test(`forgot password (${scheme})`, async ({ page }) => {
      await page.goto("/forgot-password");
      await settle(page, "screen-forgot-password");
      await expect(page).toHaveScreenshot(`forgot-password-${scheme}.png`, { fullPage: true });
    });

    test(`set password (${scheme})`, async ({ page }) => {
      await page.goto(await recoveryLink(PEOPLE.priya.email));
      await settle(page, "screen-set-password");
      await expect(page.getByLabel("New password", { exact: true })).toBeVisible();
      await expect(page).toHaveScreenshot(`set-password-${scheme}.png`, { fullPage: true });
    });

    test(`setup list (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.dana.email);
      await page.goto("/setup");
      await settle(page, "screen-setup");
      await expect(page.getByTestId("setup-status-foundation")).toHaveText("Done");
      await expect(page).toHaveScreenshot(`setup-${scheme}.png`, { fullPage: true });
    });

    test(`business details (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.dana.email);
      await page.goto("/setup/business-details");
      await settle(page, "screen-business-details");
      await expect(page.getByLabel("Legal name")).toHaveValue("Grand River Machine & Repair Ltd.");
      await expect(page).toHaveScreenshot(`business-details-${scheme}.png`, { fullPage: true });
    });

    test(`people (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/people");
      await settle(page, "screen-people");
      await expect(page.getByText("Tom Kowalczyk").first()).toBeVisible();
      await expect(page).toHaveScreenshot(`people-${scheme}.png`, { fullPage: true, mask: dates(page) });
    });

    test(`person (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto(`/m/people/person/${TOM_ID}`);
      await settle(page, "screen-person");
      await expect(page.getByText("Lockout/tagout").first()).toBeVisible();
      await expect(page).toHaveScreenshot(`person-${scheme}.png`, { fullPage: true, mask: dates(page) });
    });

    test(`add certification (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto(`/m/people/person/${TOM_ID}/add`);
      await settle(page, "screen-cert-form");
      await expect(page.locator("#cert-kind")).toBeVisible();
      await expect(page).toHaveScreenshot(`cert-form-${scheme}.png`, { fullPage: true, mask: dates(page) });
    });

    test(`training matrix (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/people/matrix");
      await settle(page, "screen-matrix");
      await expect(page.getByText("Tom Kowalczyk").first()).toBeVisible();
      await expect(page).toHaveScreenshot(`matrix-${scheme}.png`, { fullPage: true, mask: dates(page) });
    });

    test(`customers (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/customers");
      await settle(page, "screen-customers");
      await expect(page.getByText("Paris Plains Dairy").first()).toBeVisible();
      await expect(page).toHaveScreenshot(`customers-${scheme}.png`, { fullPage: true });
    });

    test(`customer (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto(`/customers/${await customerId("Paris Plains Dairy")}`);
      await settle(page, "screen-customer");
      await expect(page.getByText("Main barn").first()).toBeVisible();
      await expect(page).toHaveScreenshot(`customer-${scheme}.png`, { fullPage: true });
    });

    test(`add customer (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/customers/new");
      await settle(page, "screen-customer-form");
      await expect(page.getByLabel("Customer name")).toBeVisible();
      await expect(page).toHaveScreenshot(`customer-form-${scheme}.png`, { fullPage: true });
    });

    test(`import customers, a bad row (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/customers/import");
      await settle(page, "screen-import");
      await page.locator("#import-file").setInputFiles({ name: "customers.csv", mimeType: "text/csv", buffer: Buffer.from(BAD_IMPORT) });
      await expect(page.getByTestId("import-row")).toHaveCount(2);
      await expect(page.getByRole("button", { name: /^Import \d/ })).toHaveCount(0);
      await expect(page).toHaveScreenshot(`import-bad-row-${scheme}.png`, { fullPage: true });
    });

    test(`home (${scheme})`, async ({ page }) => {
      await page.goto("/sign-in");
      await page.getByLabel("Email").fill(PEOPLE.priya.email);
      await page.getByLabel("Password").fill(testPassword());
      await page.getByRole("button", { name: "Sign in" }).click();
      await settle(page, "screen-home");
      await expect(page).toHaveScreenshot(`home-${scheme}.png`, { fullPage: true });
    });
  });
}
