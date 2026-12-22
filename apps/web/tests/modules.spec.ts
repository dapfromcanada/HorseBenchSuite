/**
 * Slice (f): people's and customers' screens wired into the app, on the seeded LOCAL stack
 * (modules/people/SPEC.md and modules/customers/SPEC.md, "Screens" and "Tests"). Hosted copy (3000).
 *
 * - The menu's Customers and People items open their lists (the menu still comes only from
 *   foundation_my_modules()).
 * - A tech (Marcus) reads both, changes nothing, and sees only his own People row.
 * - Slice (g): the menu's Jobs opens the list of seeded jobs; a tech reads it and changes nothing.
 * - The certification form shows each rule's message.
 * - Delete certification asks first (Cancel focused; Cancel or Escape keeps it); "Delete
 *   certification" removes it. A tech sees no Delete button.
 * - On touch, the main button of list and detail pages sits in the bottom area, bottom right in
 *   thumb reach (bottom left when left-handed); on desktop it stays beside the title (§6).
 * - Import customers: a file with a bad row saves nothing and offers no Import button; a good file
 *   imports both customers; the same file again is refused row by row and saves nothing.
 */
import { readFile } from "node:fs/promises";
import { expect, test, type Browser, type Page } from "@playwright/test";
import { api, GRAND_RIVER_ID, PEOPLE, setQuotesRequired, testPassword, tokenFor } from "./local";

test.describe.configure({ mode: "serial" });

const TOM_ID = "d1000000-0000-4000-8000-000000000005";
const MARCUS_ID = "d1000000-0000-4000-8000-000000000003";
const GR_ID = "d1000000-0000-4000-8000-000000000000";
const AARON_ID = "d1000000-0000-4000-8000-000000000006";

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
  await expect(page.getByRole("button", { name: "Delete" })).toHaveCount(0);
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

test("Jobs: the menu opens the seeded list; a tech reads it and changes nothing", async ({ page, browser }) => {
  // Slice 5.5: "Quotes required" is on by default, and then the Jobs page offers "New quote" in
  // place of "Add job". This test still tests Add job, so Grand River has it off while it runs
  // (approved by the overseer, 2026-12-21).
  await setQuotesRequired(GRAND_RIVER_ID, false);
  try {
    await jobsListAndTech(page, browser);
  } finally {
    await setQuotesRequired(GRAND_RIVER_ID, true);
  }
});

async function jobsListAndTech(page: Page, browser: Browser) {
  await signIn(page, PEOPLE.priya.email);
  await menu(page).getByRole("link", { name: "Jobs" }).click();
  await expect(page).toHaveURL(/\/m\/jobs$/);
  await expect(page.getByTestId("screen-jobs")).toBeVisible();
  // Grand River's year of jobs, 50 a page (jobs E17; Derek approved 2026-12-14).
  await expect(page.getByTestId("job-row")).toHaveCount(50);
  await expect(page.getByTestId("jobs-page").first()).toHaveText("Jobs 1–50 of 360");
  await expect(page.getByTestId("job-row").first()).toContainText("1360"); // newest first
  await expect(page.getByRole("button", { name: "Add job" })).toBeVisible();
  await page.goto("/m/jobs/types");
  await expect(page.getByTestId("job-type-row")).toHaveCount(9);
  await expect(page.locator("#next-number")).toHaveValue("1361");
  await expect(page.getByTestId("next-number")).toContainText("Your jobs go up to 1360.");
  await expect(menu(page).getByRole("link", { name: "Jobs" })).toHaveAttribute("aria-current", "page");

  // Marcus, in a browser of his own.
  const other = await browser.newContext({ baseURL: test.info().project.use.baseURL });
  try {
    const tech = await other.newPage();
    await signIn(tech, PEOPLE.marcus.email);
    await tech.goto("/m/jobs");
    await expect(tech.getByTestId("job-row")).toHaveCount(50);
    await expect(tech.getByTestId("jobs-page").first()).toHaveText("Jobs 1–50 of 360");
    await expect(tech.getByRole("button", { name: "Add job" })).toHaveCount(0);
    await tech.goto("/m/jobs/new");
    await expect(tech.getByText("Only an admin or office staff can change jobs. Ask your admin.")).toBeVisible();
  } finally {
    await other.close();
  }
}

type CertRow = { id: string; client_id: string; user_id: string; kind_id: string; issued_on: string; expires_on: string | null };

/** Aaron Little's certifications, as our side (service key, local only). */
async function aaronCerts(): Promise<CertRow[]> {
  const r = await api(
    `/rest/v1/person_certifications?select=id,client_id,user_id,kind_id,issued_on,expires_on&user_id=eq.${AARON_ID}`,
    { key: "service" },
  );
  expect(r.status).toBe(200);
  return r.body as CertRow[];
}

test("delete a certification: asks first, Cancel and Escape keep it, Delete removes it", async ({ page }) => {
  const kind = await api(`/rest/v1/certification_kinds?select=id&client_id=eq.${GR_ID}&name=eq.Manual%20machining`, { key: "service" });
  const kindId = (kind.body as { id: string }[])[0]!.id;
  const start = await aaronCerts();
  const target = start.find((c) => c.kind_id === kindId)!;
  expect(target).toBeTruthy();

  try {
    await signIn(page, PEOPLE.priya.email);
    await page.goto(`/m/people/person/${AARON_ID}`);
    const row = page.getByTestId("cert-row").filter({ hasText: "Manual machining" });
    await expect(row).toHaveCount(1);
    const dialog = page.getByTestId("confirm-dialog");

    // It asks first, naming the person and the certification, with Cancel focused.
    await row.getByRole("button", { name: "Delete" }).click();
    await expect(dialog).toBeVisible();
    await expect(dialog.getByRole("heading", { name: "Delete Aaron Little's Manual machining?" })).toBeVisible();
    await expect(dialog.getByRole("button", { name: "Cancel" })).toBeFocused();

    // Cancel keeps it.
    await dialog.getByRole("button", { name: "Cancel" }).click();
    await expect(dialog).toHaveCount(0);
    await expect(row).toHaveCount(1);
    expect(await aaronCerts()).toHaveLength(start.length);

    // Escape keeps it.
    await row.getByRole("button", { name: "Delete" }).click();
    await expect(dialog).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(dialog).toHaveCount(0);
    await expect(row).toHaveCount(1);
    expect(await aaronCerts()).toHaveLength(start.length);

    // "Delete certification" removes it, on screen and in the database.
    await row.getByRole("button", { name: "Delete" }).click();
    await dialog.getByRole("button", { name: "Delete certification" }).click();
    await expect(dialog).toHaveCount(0);
    await expect(row).toHaveCount(0);
    await expect(page.getByTestId("cert-row")).toHaveCount(start.length - 1);
    const after = await aaronCerts();
    expect(after.map((c) => c.id)).not.toContain(target.id);
    expect(after).toHaveLength(start.length - 1);
  } finally {
    // Put it back the app's way (Priya, the office), so later tests and screenshots see the seed.
    if (!(await aaronCerts()).some((c) => c.kind_id === kindId)) {
      const token = await tokenFor(PEOPLE.priya.email, testPassword());
      const back = await api("/rest/v1/person_certifications", {
        method: "POST",
        bearer: token,
        body: { client_id: target.client_id, user_id: target.user_id, kind_id: target.kind_id, issued_on: target.issued_on, expires_on: target.expires_on },
      });
      expect(back.status, JSON.stringify(back.body)).toBeLessThan(300);
    }
  }
  expect(await aaronCerts()).toHaveLength(start.length);
});

/**
 * The page's main button on touch (GUI_Standards.md §6): in the bottom area above the menu, the
 * last button there, at the thumb's side. `hand` is the per-browser setting (hbs.hand).
 */
async function mainButtonInThumbReach(page: Page, name: string, hand: "right" | "left") {
  const area = page.getByTestId("touch-actions");
  const button = area.getByRole("button", { name, exact: true });
  await expect(button).toBeVisible();
  await expect(area.getByRole("button").last()).toHaveText(name); // main button last in the DOM
  const view = page.viewportSize()!;
  const a = (await area.boundingBox())!;
  const b = (await button.boundingBox())!;
  const bar = (await page.getByRole("navigation", { name: "Menu" }).boundingBox())!;
  expect(a.y + a.height).toBeLessThanOrEqual(bar.y + 1); // right above the menu bar
  expect(b.y).toBeGreaterThan(view.height / 2); // in the bottom half of the screen
  const others = await area.getByRole("button").evaluateAll((els) =>
    els.map((e) => e.getBoundingClientRect()).map((r) => ({ x: r.x, right: r.right, y: r.y })),
  );
  const lastRow = others.filter((r) => Math.abs(r.y - b.y) < 2);
  if (hand === "right") {
    expect(view.width - (b.x + b.width)).toBeLessThanOrEqual(24); // at the right edge
    expect(Math.max(...lastRow.map((r) => r.right))).toBeLessThanOrEqual(b.x + b.width + 1); // nearest the thumb
  } else {
    expect(b.x).toBeLessThanOrEqual(24); // at the left edge
    expect(Math.min(...lastRow.map((r) => r.x))).toBeGreaterThanOrEqual(b.x - 1);
  }
}

for (const hand of ["right", "left"] as const) {
  test(`touch (${hand}-handed): the main button of list and detail pages is in thumb reach`, async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await page.addInitScript((h) => {
      window.localStorage.setItem("hbs.layout", "touch");
      if (h === "left") window.localStorage.setItem("hbs.hand", "left");
      else window.localStorage.removeItem("hbs.hand");
    }, hand);
    await signIn(page, PEOPLE.priya.email);
    await expect(page.locator("[data-layout=touch]")).toHaveAttribute("data-hand", hand);

    // List pages.
    await page.goto("/customers");
    await expect(page.getByTestId("customer-card").first()).toBeVisible();
    await mainButtonInThumbReach(page, "Add customer", hand);
    await page.goto("/m/people");
    await expect(page.getByTestId("screen-people")).toBeVisible();
    // No main button here; its buttons move down too, the last one nearest the thumb.
    await mainButtonInThumbReach(page, "View certification types", hand);
    // Detail pages: a customer (four buttons, Add site the main one) and a person.
    await page.goto(`/customers/${await customerId("Paris Plains Dairy")}`);
    await expect(page.getByRole("heading", { name: "Paris Plains Dairy" })).toBeVisible();
    await mainButtonInThumbReach(page, "Add site", hand);
    await expect(page.getByTestId("screen-customer").getByRole("button", { name: "Add site" })).toHaveCount(0);
    await page.goto(`/m/people/person/${TOM_ID}`);
    await expect(page.getByRole("heading", { name: "Tom Kowalczyk" })).toBeVisible();
    await mainButtonInThumbReach(page, "Add certification", hand);
  });
}

test("desktop: the main button stays beside the title", async ({ page }) => {
  await signIn(page, PEOPLE.priya.email);
  await page.goto("/customers");
  await expect(page.getByTestId("touch-actions")).toHaveCount(0);
  const title = (await page.getByRole("heading", { name: "Customers" }).boundingBox())!;
  const add = (await page.getByTestId("screen-customers").getByRole("button", { name: "Add customer" }).boundingBox())!;
  expect(Math.abs(add.y + add.height / 2 - (title.y + title.height / 2))).toBeLessThan(24);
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
