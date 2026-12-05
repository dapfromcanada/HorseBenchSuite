/**
 * Slice (f): people's and customers' screens wired into the app, on the seeded LOCAL stack
 * (modules/people/SPEC.md and modules/customers/SPEC.md, "Screens" and "Tests"). Hosted copy (3000).
 *
 * - The menu's Customers and People items open their lists (the menu still comes only from
 *   foundation_my_modules()).
 * - A tech (Marcus) reads both, changes nothing, and sees only his own People row.
 * - The certification form shows each rule's message.
 * - Import customers: a file with a bad row saves nothing and offers no Import button; a good file
 *   imports both customers; the same file again is refused row by row and saves nothing.
 */
import { readFile } from "node:fs/promises";
import { expect, test, type Page } from "@playwright/test";
import { api, PEOPLE, testPassword, tokenFor } from "./local";

test.describe.configure({ mode: "serial" });

const TOM_ID = "d1000000-0000-4000-8000-000000000005";
const MARCUS_ID = "d1000000-0000-4000-8000-000000000003";
const GR_ID = "d1000000-0000-4000-8000-000000000000";

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page.getByTestId("screen-home")).toBeVisible();
}

function menu(page: Page) {
  return page.getByRole("navigation", { name: "Menu" });
}

/** Grand River's customer names, as our side (service key, local only). */
async function grCustomers(): Promise<string[]> {
  const r = await api(`/rest/v1/customers?select=name&client_id=eq.${GR_ID}&order=name`, { key: "service" });
  expect(r.status).toBe(200);
  return (r.body as { name: string }[]).map((c) => c.name).sort();
}

async function customerId(name: string): Promise<string> {
  const r = await api(`/rest/v1/customers?select=id&name=eq.${encodeURIComponent(name)}`, { key: "service" });
  const rows = r.body as { id: string }[];
  expect(rows).toHaveLength(1);
  return rows[0]!.id;
}

test("Priya: the menu's Customers and People open their lists", async ({ page }) => {
  const names = await grCustomers();
  expect(names).toHaveLength(5);
  await signIn(page, PEOPLE.priya.email);

  await menu(page).getByRole("link", { name: "Customers" }).click();
  await expect(page).toHaveURL(/\/customers$/);
  await expect(page.getByTestId("screen-customers")).toBeVisible();
  await expect(page.getByTestId("customer-row")).toHaveCount(5);
  for (const n of names) await expect(page.getByTestId("screen-customers").getByText(n, { exact: true })).toBeVisible();
  await expect(page.getByRole("button", { name: "Add customer" })).toBeVisible();

  await menu(page).getByRole("link", { name: "People" }).click();
  await expect(page).toHaveURL(/\/m\/people$/);
  await expect(page.getByTestId("screen-people")).toBeVisible();
  await expect(page.getByTestId("person-row")).toHaveCount(8); // Grand River's 8 people
  await expect(page.getByTestId("screen-people").getByText("Olive Other")).toHaveCount(0);

  // The old module page for customers goes to the list too.
  await page.goto("/m/customers");
  await expect(page).toHaveURL(/\/customers$/);
  await expect(page.getByTestId("customer-row")).toHaveCount(5);

  // A page under an item keeps that item marked: a person is under People, a customer under
  // Customers, Business details under Setup's address (Priya has no Setup item).
  await page.goto(`/m/people/person/${TOM_ID}`);
  await expect(menu(page).getByRole("link", { name: "People" })).toHaveAttribute("aria-current", "page");
  await expect(menu(page).getByRole("link", { name: "Home" })).not.toHaveAttribute("aria-current", "page");
  await page.goto(`/customers/${await customerId("Paris Plains Dairy")}`);
  await expect(menu(page).getByRole("link", { name: "Customers" })).toHaveAttribute("aria-current", "page");
});

test("Marcus (tech): both read-only, and only his own People row", async ({ page }) => {
  // e2e.spec.ts's reset-password test gives Marcus a new password; put the test one back.
  const back = await api(`/auth/v1/admin/users/${MARCUS_ID}`, { method: "PUT", key: "service", body: { password: testPassword() } });
  expect(back.status).toBe(200);
  await signIn(page, PEOPLE.marcus.email);

  await menu(page).getByRole("link", { name: "Customers" }).click();
  await expect(page.getByTestId("customer-row")).toHaveCount(5);
  await expect(page.getByRole("button", { name: /^(Add|Import)/ })).toHaveCount(0);
  await page.goto(`/customers/${await customerId("Paris Plains Dairy")}`);
  const customer = page.getByTestId("screen-customer");
  await expect(customer.getByRole("heading", { name: "Paris Plains Dairy" })).toBeVisible();
  await expect(customer.getByRole("button", { name: /^(Add|Edit|Archive|Delete|Bring back)/ })).toHaveCount(0);
  await page.goto("/customers/new");
  await expect(page.getByText("Only an admin or office staff can change customers. Ask your admin.")).toBeVisible();
  await expect(page.getByLabel("Customer name")).toHaveCount(0);

  await menu(page).getByRole("link", { name: "People" }).click();
  await expect(page.getByTestId("screen-people")).toBeVisible();
  await expect(page.getByTestId("person-row")).toHaveCount(1);
  await expect(page.getByTestId("person-row")).toContainText("Marcus Bell");
  await page.getByRole("link", { name: "Marcus Bell" }).click();
  await expect(page).toHaveURL(new RegExp(`/m/people/person/${MARCUS_ID}$`));
  await expect(page.getByRole("button", { name: "Add certification" })).toHaveCount(0);
  await expect(page.getByRole("button", { name: "Change" })).toHaveCount(0);
  await page.goto(`/m/people/person/${TOM_ID}`);
  await expect(page.getByText("You can only see your own certifications.")).toBeVisible();
  await page.goto(`/m/people/person/${MARCUS_ID}/add`);
  await expect(page.getByText("Only an admin or office staff can change certifications.")).toBeVisible();
});

test("the certification form shows each rule's message", async ({ page }) => {
  const before = await api(`/rest/v1/person_certifications?select=id&user_id=eq.${TOM_ID}`, { key: "service" });
  await signIn(page, PEOPLE.priya.email);
  await page.goto(`/m/people/person/${TOM_ID}`);
  await expect(page.getByRole("heading", { name: "Tom Kowalczyk" })).toBeVisible();
  await page.getByRole("button", { name: "Add certification" }).click();
  await expect(page.getByTestId("screen-cert-form")).toBeVisible();

  // Nothing filled in: both required fields say so.
  await page.getByRole("button", { name: "Save certification" }).click();
  await expect(page.getByText("Choose a certification.").first()).toBeVisible();
  await expect(page.getByText("Add the date it was issued.").first()).toBeVisible();

  // Expiry before issue.
  await page.locator("#cert-kind").selectOption({ label: "Forklift" });
  await page.locator("#cert-issued").fill("2026-06-01");
  await page.locator("#cert-expires").fill("2026-05-01");
  await page.locator("#cert-note").click();
  await expect(page.getByText("The expiry date can't be before the issue date.").first()).toBeVisible();

  // One he already holds: the database's own words.
  await page.locator("#cert-kind").selectOption({ label: "Lockout/tagout" });
  await page.locator("#cert-expires").fill("");
  await page.getByRole("button", { name: "Save certification" }).click();
  await expect(page.getByText("Tom Kowalczyk already has Lockout/tagout. Change the dates on it instead.").first()).toBeVisible();

  const after = await api(`/rest/v1/person_certifications?select=id&user_id=eq.${TOM_ID}`, { key: "service" });
  expect((after.body as unknown[]).length).toBe((before.body as unknown[]).length);
});

test("import customers: a bad row saves nothing; a good file imports; the same file again is refused", async ({ page }) => {
  const NEW = ["Test Import Farm A", "Test Import Farm B"];
  const start = await grCustomers();
  await signIn(page, PEOPLE.priya.email);
  await page.goto("/customers");
  await page.getByRole("button", { name: "Import customers" }).click();
  await expect(page.getByTestId("screen-import")).toBeVisible();

  // The template comes from "Download template".
  const [download] = await Promise.all([page.waitForEvent("download"), page.getByRole("button", { name: "Download template" }).click()]);
  expect(download.suggestedFilename()).toBe("customers-template.csv");
  const template = await readFile(await download.path(), "utf8");
  const [header, ...rows] = template.trim().split(/\r?\n/);
  expect(header).toBe("Customer,Contact,Phone,Email,Notes,Site,Street,City,Province,Postal code,Site notes");
  const good = [
    header,
    rows[0]!.replace("Paris Plains Dairy", NEW[0]!),
    rows[1]!.replace("Paris Plains Dairy", NEW[1]!).replace(",,,,,", ",Sam Sample,519-555-0111,,,"),
  ].join("\r\n");
  const bad = [header, rows[0]!.replace("Paris Plains Dairy", NEW[0]!), rows[1]!.replace("Paris Plains Dairy", NEW[1]!).replace("N3L 0A1", "XYZ")].join("\r\n");
  const file = page.locator("#import-file");

  try {
    // A file with one bad row: the row and its problem are listed, no Import button, nothing saved.
    await file.setInputFiles({ name: "bad.csv", mimeType: "text/csv", buffer: Buffer.from(bad) });
    await expect(page.getByTestId("import-preview")).toBeVisible();
    await expect(page.getByTestId("import-row")).toHaveCount(2);
    const badRow = page.getByTestId("import-row").filter({ hasText: NEW[1]! });
    await expect(badRow).toContainText("Fix");
    await expect(badRow).toContainText(/postal code/i);
    await expect(page.getByRole("button", { name: /^Import \d/ })).toHaveCount(0);
    expect(await grCustomers()).toEqual(start);

    // A good file: "Import 2 customers" saves both.
    await file.setInputFiles({ name: "good.csv", mimeType: "text/csv", buffer: Buffer.from(good) });
    await expect(page.getByTestId("import-row").filter({ hasText: "Ready" })).toHaveCount(2);
    await page.getByRole("button", { name: "Import 2 customers" }).click();
    await expect(page.getByText("Imported 2 customers with 2 sites.")).toBeVisible();
    expect(await grCustomers()).toEqual([...start, ...NEW].sort());

    // The same file again: every row is refused, nothing saved.
    await page.goto("/customers/import");
    await file.setInputFiles({ name: "good.csv", mimeType: "text/csv", buffer: Buffer.from(good) });
    await expect(page.getByTestId("import-row")).toHaveCount(2);
    for (const n of NEW) {
      await expect(page.getByTestId("import-row").filter({ hasText: `There's already a customer called ${n}` })).toHaveCount(1);
    }
    await expect(page.getByRole("button", { name: /^Import \d/ })).toHaveCount(0);
    expect(await grCustomers()).toEqual([...start, ...NEW].sort());
  } finally {
    // Take the two test customers away again, the app's way (Priya, customers_delete: the
    // customer with its sites), so later tests see the seed.
    const token = await tokenFor(PEOPLE.priya.email, testPassword());
    for (const n of NEW) {
      const r = await api(`/rest/v1/customers?select=id&name=eq.${encodeURIComponent(n)}`, { key: "service" });
      for (const { id } of r.body as { id: string }[]) {
        const gone = await api("/rest/v1/rpc/customers_delete", { method: "POST", bearer: token, body: { what: "customer", id } });
        expect(gone.status, JSON.stringify(gone.body)).toBeLessThan(300);
      }
    }
  }
  expect(await grCustomers()).toEqual(start);
});
