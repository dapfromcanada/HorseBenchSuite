import { expect, test, type Page } from "@playwright/test";
// In apps/web/tests this is "./local".
import { api, resetDatabase, testPassword, tokenFor } from "../../../../apps/web/tests/local";

/**
 * Phase 5 slice 5.6 (Derek approved 2026-12-22): money's billing pieces on jobs' pages.
 * Dana (admin) writes a quote with an "ours" and an "outside" expected work order, approves it,
 * records it accepted and makes the job, all through money's own tables and functions.
 * - Priya (office: billing, quotes): the job has the "Billing" tab (money's JobBilling) and the
 *   "Quoted vs actual" tab (money's QuotedVsActual); the outside work order has a "Billing" tab
 *   (money's OutsideBilling), the "ours" one doesn't; job 1353 (no quote) has neither job tab.
 * - Marcus (tech: neither): no Billing or Quoted vs actual tab, and no Billing tab on the outside
 *   work order.
 * Changes the database: resets before and after.
 */

const PRIYA = "priya.raman@grandriver.test";
const MARCUS = "marcus.bell@grandriver.test";
const DANA = "dana.whitfield@grandriver.test";

let jobId = "";
let job1353 = "";
let outsideNumber = 0;
let oursNumber = 0;

/** The reset restarts the API: retry once on a dropped connection only. */
async function token(email: string): Promise<string> {
  try {
    return await tokenFor(email, testPassword());
  } catch (e) {
    if (!(e instanceof TypeError && e.message === "fetch failed")) throw e;
    return tokenFor(email, testPassword());
  }
}

/** One call as Dana; fails the test with the database's answer if it is refused. */
async function asDana(path: string, method: string, body?: unknown): Promise<unknown> {
  const r = await api(path, { method, bearer: await token(DANA), body });
  expect(r.status, `${method} ${path}: ${JSON.stringify(r.body)}`).toBeLessThan(300);
  return r.body;
}

const one = (body: unknown) => (body as Record<string, unknown>[])[0];

function yesterday(): string {
  return new Date(Date.now() - 24 * 3600 * 1000).toISOString().slice(0, 10);
}

test.beforeAll(async () => {
  test.setTimeout(180_000);
  await resetDatabase();
  const source = one(await asDana("/rest/v1/jobs?number=eq.1353&select=id,customer_id,site_id,equipment_id,job_type_id", "GET")) as Record<string, string>;
  job1353 = source.id;
  const vendor = one(await asDana("/rest/v1/vendors?archived_at=is.null&select=id&order=name&limit=1", "GET")) as { id: string };
  const quote = one(
    await asDana("/rest/v1/money_quotes", "POST", {
      customer_id: source.customer_id, site_id: source.site_id, equipment_id: source.equipment_id, job_type_id: source.job_type_id,
      title: "Move the grinder", style: "full",
    }),
  ) as { id: string };
  const planned = (await asDana("/rest/v1/money_planned_work_orders", "POST", [
    { quote_id: quote.id, title: "Rig and move", kind: "ours", vendor_id: null, position: 1 },
    { quote_id: quote.id, title: "Pour slab", kind: "outside", vendor_id: vendor.id, position: 2 },
  ])) as { id: string; title: string }[];
  const slab = planned.find((p) => p.title === "Pour slab")!;
  await asDana("/rest/v1/money_quote_lines", "POST", [
    { quote_id: quote.id, kind: "labour", description: "Riggers", qty: 1, unit_price_cents: 1200000, vendor_id: null, planned_work_order_id: null, position: 1 },
    { quote_id: quote.id, kind: "outside", description: "Pour slab", qty: 1, unit_price_cents: 595000, vendor_id: vendor.id, planned_work_order_id: slab.id, position: 2 },
  ]);
  await asDana("/rest/v1/rpc/money_approve_quote", "POST", { quote_id: quote.id });
  await asDana("/rest/v1/rpc/money_record_quote_answer", "POST", {
    quote_id: quote.id, accepted: true, by_name: "Pat Customer", answered_on: yesterday(), how: "phone",
  });
  jobId = (await asDana("/rest/v1/rpc/money_make_job", "POST", { quote_id: quote.id })) as string;
  const wos = (await asDana(`/rest/v1/work_orders?job_id=eq.${jobId}&select=number,kind`, "GET")) as { number: number; kind: string }[];
  outsideNumber = wos.find((w) => w.kind === "outside")!.number;
  oursNumber = wos.find((w) => w.kind === "ours")!.number;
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

async function shot(page: Page, name: string) {
  if (process.env.HBS_SHOTS) await page.screenshot({ path: `${process.env.HBS_SHOTS}/${name}.png`, fullPage: true });
}

async function open(page: Page, path: string) {
  await page.goto(path);
  await expect(page.getByRole("tab", { name: "Details" })).toBeVisible({ timeout: 15_000 });
}

const tab = (page: Page, name: string) => page.getByRole("tab", { name, exact: true });

test("slice 5.6: office gets the Billing and Quoted vs actual tabs, and Billing on the outside work order", async ({ page }) => {
  await signIn(page, PRIYA);
  await open(page, `/m/jobs/job/${jobId}`);
  await tab(page, "Billing").click();
  await expect(page.getByTestId("job-billing-words")).toContainText("Agreed");
  await shot(page, "billing-job-billing");
  await tab(page, "Quoted vs actual").click();
  await expect(page.getByTestId("quoted-vs-actual")).toBeVisible();
  await shot(page, "billing-job-quoted-vs-actual");

  await open(page, `/m/jobs/job/${jobId}/work-orders/${outsideNumber}`);
  await tab(page, "Billing").click();
  await expect(page.getByTestId("outside-billing")).toBeVisible();
  await shot(page, "billing-outside-work-order");
  await open(page, `/m/jobs/job/${jobId}/work-orders/${oursNumber}`);
  await expect(tab(page, "Billing")).toHaveCount(0);

  await open(page, `/m/jobs/job/${job1353}`);
  await expect(tab(page, "Work orders")).toBeVisible();
  await expect(tab(page, "Billing")).toHaveCount(0);
  await expect(tab(page, "Quoted vs actual")).toHaveCount(0);
});

test("slice 5.6: a tech gets none of the billing tabs", async ({ page }) => {
  await signIn(page, MARCUS);
  await open(page, `/m/jobs/job/${jobId}`);
  await expect(tab(page, "Work orders")).toBeVisible();
  await expect(tab(page, "Billing")).toHaveCount(0);
  await expect(tab(page, "Quoted vs actual")).toHaveCount(0);
  await open(page, `/m/jobs/job/${jobId}/work-orders/${outsideNumber}`);
  await expect(tab(page, "Documents")).toBeVisible();
  await expect(tab(page, "Billing")).toHaveCount(0);
  await shot(page, "billing-outside-work-order-tech");
});
