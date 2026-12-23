import { expect, test, type Page } from "@playwright/test";
// In apps/web/tests this is "./local".
import { api, resetDatabase, testPassword, tokenFor } from "../../../../apps/web/tests/local";

/**
 * Slice 5.4 (Derek approved 2026-12-21): outside and client work, waits-for, permits, documents and
 * warnings on the office screens.
 * Priya plans an open job: WO 2 "Pour slab" is outside work and needs a building permit (not
 * approved yet); WO 3 "Rig and move" waits for WO 2. The Work orders tab shows each row's kind and
 * WO 2's warning; the Permits tab lists the permit; WO 2's page shows its kind and the warning in
 * the yellow box; she adds the vendor's quote as a PDF on its Documents tab. The Work order form
 * shows Kind and Waits for. Approving the permit (valid on the day) makes the warning go away.
 * Marcus, a tech on none of it, sees no permits and no documents.
 * Changes the database: resets before and after.
 */

const PRIYA = "priya.raman@grandriver.test";
const MARCUS = "marcus.bell@grandriver.test";

test.beforeAll(() => resetDatabase());
test.afterAll(() => resetDatabase());

async function token(email: string): Promise<string> {
  try {
    return await tokenFor(email, testPassword());
  } catch (e) {
    if (!(e instanceof TypeError && e.message === "fetch failed")) throw e;
    return tokenFor(email, testPassword());
  }
}

async function rpc(bearer: string, name: string, body: Record<string, unknown>) {
  const r = await api(`/rest/v1/rpc/${name}`, { method: "POST", bearer, body });
  expect(r.status, `${name}: ${JSON.stringify(r.body)}`).toBeLessThan(300);
  return r.body;
}

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));
}

async function signOut(page: Page) {
  await page.context().clearCookies();
  await page.evaluate(() => window.localStorage.clear());
}

async function shot(page: Page, name: string) {
  if (process.env.HBS_SHOTS) await page.screenshot({ path: `${process.env.HBS_SHOTS}/${name}.png`, fullPage: true });
}

const today = () => new Date().toLocaleDateString("en-CA", { timeZone: "America/Toronto" });
const inDays = (n: number) => {
  const d = new Date(`${today()}T12:00:00`);
  d.setDate(d.getDate() + n);
  return d.toLocaleDateString("en-CA");
};

/** A tiny PDF, enough for the storage server to take it as application/pdf. */
const PDF = Buffer.from("%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n");

test("slice 5.4: kind, waits-for, permits, documents and warnings on the office screens", async ({ page }) => {
  const priya = await token(PRIYA);
  const open = await api(`/rest/v1/jobs?status=eq.open&select=id,number&order=number&limit=1`, { bearer: priya });
  const job = (open.body as { id: string; number: number }[])[0];
  expect(job, JSON.stringify(open.body)).toBeTruthy();

  // Part 2: outside work with no vendor warns too, so WO 2 gets its vendor here (vendors.sql and
  // jobs-vendors.spec.ts check the vendor warnings).
  // The seed has Grand River's Bayview Concrete now: use it; add it only if it's missing (as our
  // side, local only).
  let vendor = await api(`/rest/v1/vendors?client_id=eq.d1000000-0000-4000-8000-000000000000&name=eq.Bayview%20Concrete&select=id`, { key: "service" });
  if (!(vendor.body as { id: string }[]).length) {
    vendor = await api(`/rest/v1/vendors?select=id`, {
      method: "POST", key: "service", body: { client_id: "d1000000-0000-4000-8000-000000000000", name: "Bayview Concrete", kind: "contractor" },
    });
  }
  expect(vendor.status, JSON.stringify(vendor.body)).toBeLessThan(300);
  expect((vendor.body as { id: string }[]).length, "Bayview Concrete").toBe(1);
  const wo2 = (await rpc(priya, "jobs_save_work_order_plan", {
    work_order_id: null, job_id: job.id, title: "Pour slab", work_on: inDays(5), start_time: null,
    expected_minutes: null, notes: null, kind_ids: [], kind: "outside", waits_for_ids: [],
    vendor_id: (vendor.body as { id: string }[])[0].id, vendor_cost_cents: null, vendor_quote_good_until: null,
  })) as string;
  const wo3 = (await rpc(priya, "jobs_save_work_order_plan", {
    work_order_id: null, job_id: job.id, title: "Rig and move", work_on: inDays(7), start_time: null,
    expected_minutes: null, notes: null, kind_ids: [], kind: "ours", waits_for_ids: [wo2],
  })) as string;
  expect(wo3).toBeTruthy();
  const permit = (await rpc(priya, "jobs_save_permit", {
    permit_id: null, job_id: job.id, kind: "Building permit", issued_by: "City of Brantford", number: "BP-1182",
    cost_cents: 35000, status: "needed", valid_from: null, valid_to: null, notes: null, work_order_ids: [wo2],
  })) as string;

  // The Job page: kinds and WO 2's warning on the Work orders tab; the Permits tab.
  await signIn(page, PRIYA);
  await page.goto(`/m/jobs/job/${job.id}`);
  await page.getByRole("tab", { name: "Work orders" }).click();
  const rows = page.getByTestId("work-order-row");
  await expect(rows).toHaveCount(3, { timeout: 15_000 });
  await expect(rows.nth(1).getByTestId("work-order-kind")).toHaveText("Outside");
  await expect(rows.nth(2).getByTestId("work-order-kind")).toHaveText("Ours");
  await expect(rows.nth(1)).toContainText("1 warning");
  await shot(page, "planning-work-orders-tab");

  await page.getByRole("tab", { name: "Permits" }).click();
  const permitRow = page.getByTestId("permit-row");
  await expect(permitRow).toHaveCount(1);
  await expect(permitRow).toContainText("Building permit");
  await expect(permitRow).toContainText("BP-1182");
  await expect(permitRow).toContainText("$350.00");
  await expect(permitRow).toContainText("WO 2");
  await expect(permitRow).toContainText("Needed");
  await shot(page, "planning-permits-tab");

  // WO 2's page: Outside, the warning in the yellow box, no Time tab (nobody's time on outside work).
  await page.goto(`/m/jobs/job/${job.id}/work-orders/2`);
  await expect(page.getByTestId("work-order-kind")).toHaveText("Outside", { timeout: 15_000 });
  await expect(page.getByTestId("work-order-warnings")).toContainText("Warning: Building permit isn't approved yet.");
  await expect(page.getByRole("tab", { name: "Time" })).toHaveCount(0);
  await shot(page, "planning-work-order");

  // Its Documents tab: add the vendor's quote.
  await page.getByRole("tab", { name: "Documents" }).click();
  await expect(page.getByTestId("work-order-documents")).toContainText("No documents yet.");
  await page.getByRole("button", { name: "Add document" }).click();
  await page.locator("#document-kind").selectOption("vendor_quote");
  await page.locator("#document-file").setInputFiles({ name: "Bayview quote.pdf", mimeType: "application/pdf", buffer: PDF });
  await page.getByTestId("document-form").getByRole("button", { name: "Add document" }).click();
  await expect(page.getByTestId("document-form")).toHaveCount(0, { timeout: 15_000 });
  const doc = page.getByTestId("document-row");
  await expect(doc).toHaveCount(1, { timeout: 15_000 });
  await expect(doc).toContainText("Bayview quote.pdf");
  await expect(doc).toContainText("Vendor quote");
  await shot(page, "planning-documents");

  // The form for WO 3: Kind and Waits for.
  await page.goto(`/m/jobs/job/${job.id}/work-orders/3/edit`);
  await expect(page.locator("#work-order-kind")).toHaveValue("ours", { timeout: 15_000 });
  await expect(page.locator("#wo-waits-2")).toBeChecked();
  await expect(page.locator("#wo-waits-1")).not.toBeChecked();
  await shot(page, "planning-work-order-form");
  await page.getByRole("button", { name: "Cancel" }).click();

  // WO 3's page names what it waits for.
  await page.goto(`/m/jobs/job/${job.id}/work-orders/3`);
  await expect(page.getByTestId("work-order-waits-for")).toHaveText("WO 2 Pour slab", { timeout: 15_000 });

  // Approve the permit on its form, valid on WO 2's day: the warning goes away by itself.
  await page.goto(`/m/jobs/job/${job.id}/permits/${permit}`);
  await expect(page.locator("#permit-kind")).toHaveValue("Building permit", { timeout: 15_000 });
  await shot(page, "planning-permit-form");
  await page.locator("#permit-status").selectOption("approved");
  await page.locator("#permit-from").fill(today());
  await page.locator("#permit-to").fill(inDays(30));
  await page.getByRole("button", { name: "Save permit" }).click();
  await page.waitForURL((u) => u.pathname === `/m/jobs/job/${job.id}`);
  await page.goto(`/m/jobs/job/${job.id}/work-orders/2`);
  await expect(page.getByTestId("work-order-kind")).toHaveText("Outside", { timeout: 15_000 });
  await expect(page.getByTestId("work-order-warnings")).toHaveCount(0);

  // Marcus is on none of this job's work orders: no permits, no documents.
  await signOut(page);
  await signIn(page, MARCUS);
  await page.goto(`/m/jobs/job/${job.id}`);
  await page.getByRole("tab", { name: "Permits" }).click();
  await expect(page.getByTestId("job-permits")).toContainText("No permits on this job.", { timeout: 15_000 });
  await page.goto(`/m/jobs/job/${job.id}/work-orders/2`);
  await page.getByRole("tab", { name: "Documents" }).click();
  await expect(page.getByTestId("work-order-documents")).toContainText("No documents yet.");
});
