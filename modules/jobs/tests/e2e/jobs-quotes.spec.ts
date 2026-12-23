import { expect, test, type Page } from "@playwright/test";
// In apps/web/tests this is "./local".
import { api, resetDatabase, testPassword, tokenFor } from "../../../../apps/web/tests/local";

/**
 * Phase 5 slice 5.5 (Derek approved 2026-12-21): a job made from a quote, and a change order.
 * Dana (admin: quotes and approve_quotes) writes a quote for job 1353's customer, site, machine and
 * job type through money's own tables and functions, approves it, records it accepted, makes the
 * job, then adds change order CO-1 with one work order and records it accepted.
 * - Priya (office, quotes): the Jobs list has "New quote", not "Add job"; the Job page shows the
 *   quote number and the agreed total, and money's "Change orders" tab lists CO-1; CO-1's work
 *   order says "From CO-1".
 * - Marcus (tech, no quotes): the same job with no Quote, no Agreed total, no Change orders tab.
 * - Quotes required off (Dana): Priya gets "Add job" back, and the job has no Quote facts or tab.
 * Changes the database: resets before and after.
 */

const GR = "d1000000-0000-4000-8000-000000000000";
const PRIYA = "priya.raman@grandriver.test";
const MARCUS = "marcus.bell@grandriver.test";
const DANA = "dana.whitfield@grandriver.test";

let jobId = "";
let coWorkOrder = 0;
let agreed = { quote_number: "", words: "" };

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
  const d = new Date(Date.now() - 24 * 3600 * 1000);
  return d.toISOString().slice(0, 10);
}

test.beforeAll(async () => {
  test.setTimeout(180_000);
  await resetDatabase();
  const source = one(await asDana("/rest/v1/jobs?number=eq.1353&select=customer_id,site_id,equipment_id,job_type_id", "GET"));
  const quote = one(
    await asDana("/rest/v1/money_quotes", "POST", { ...source, title: "Move the grinder", style: "full" }),
  ) as { id: string };
  await asDana("/rest/v1/money_quote_lines", "POST", {
    quote_id: quote.id, kind: "labour", description: "Riggers", qty: 1, unit_price_cents: 1795000,
  });
  await asDana("/rest/v1/money_planned_work_orders", "POST", { quote_id: quote.id, title: "Rig and move", kind: "ours", position: 1 });
  await asDana("/rest/v1/rpc/money_approve_quote", "POST", { quote_id: quote.id });
  await asDana("/rest/v1/rpc/money_record_quote_answer", "POST", {
    quote_id: quote.id, accepted: true, by_name: "Pat Customer", answered_on: yesterday(), how: "phone",
  });
  jobId = (await asDana("/rest/v1/rpc/money_make_job", "POST", { quote_id: quote.id })) as string;

  const co = one(await asDana("/rest/v1/money_change_orders", "POST", { job_id: jobId, title: "Extra anchors" })) as { id: string };
  await asDana("/rest/v1/money_quote_lines", "POST", {
    change_order_id: co.id, kind: "other", description: "Anchors", qty: 1, unit_price_cents: 125000,
  });
  await asDana("/rest/v1/money_planned_work_orders", "POST", { change_order_id: co.id, title: "Set anchors", kind: "ours", position: 1 });
  await asDana("/rest/v1/rpc/money_approve_change_order", "POST", { change_order_id: co.id });
  await asDana("/rest/v1/rpc/money_record_change_order_answer", "POST", {
    change_order_id: co.id, accepted: true, by_name: "Pat Customer", answered_on: yesterday(), how: "email",
  });

  const wo = one(await asDana(`/rest/v1/work_orders?job_id=eq.${jobId}&change_order_id=not.is.null&select=number`, "GET")) as { number: number };
  coWorkOrder = wo.number;
  agreed = one(await asDana(`/rest/v1/money_job_agreed_v1?job_id=eq.${jobId}&select=quote_number,words`, "GET")) as typeof agreed;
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

async function openJob(page: Page) {
  await page.goto(`/m/jobs/job/${jobId}`);
  await expect(page.getByRole("tab", { name: "Details" })).toBeVisible({ timeout: 15_000 });
}

test("slice 5.5: the setup made a job from the quote and a change order work order", () => {
  expect(jobId).not.toBe("");
  expect(coWorkOrder).toBe(2);
  expect(agreed.quote_number).toMatch(/^Q-\d+$/);
  expect(agreed.words).toContain("CO-1");
});

test("slice 5.5: office sees New quote, the quote, the agreed total and the Change orders tab", async ({ page }) => {
  await signIn(page, PRIYA);
  await page.goto("/m/jobs");
  await expect(page.getByTestId("jobs-new-quote")).toBeVisible({ timeout: 15_000 });
  await expect(page.getByRole("button", { name: "Add job" })).toHaveCount(0);
  await shot(page, "quotes-jobs-list-new-quote");

  await openJob(page);
  await expect(page.getByTestId("job-quote")).toHaveText(agreed.quote_number);
  await expect(page.getByTestId("job-agreed-total")).toHaveText(agreed.words);
  await shot(page, "quotes-job-details");
  await page.getByRole("tab", { name: "Change orders" }).click();
  await expect(page.getByTestId("job-change-order")).toHaveCount(1);
  await expect(page.getByTestId("job-change-order")).toContainText("CO-1");
  await shot(page, "quotes-job-change-orders");

  await page.goto(`/m/jobs/job/${jobId}/work-orders/${coWorkOrder}`);
  await expect(page.getByTestId("work-order-change-order")).toHaveText("From CO-1", { timeout: 15_000 });
  await shot(page, "quotes-work-order-from-co-1");
  await page.goto(`/m/jobs/job/${jobId}/work-orders/1`);
  await expect(page.getByText("Rig and move").first()).toBeVisible({ timeout: 15_000 });
  await expect(page.getByTestId("work-order-change-order")).toHaveCount(0);
});

test("slice 5.5: a tech sees no quote, no agreed total and no Change orders tab", async ({ page }) => {
  await signIn(page, MARCUS);
  await openJob(page);
  await expect(page.getByRole("tab", { name: "Work orders" })).toBeVisible();
  await expect(page.getByRole("tab", { name: "Change orders" })).toHaveCount(0);
  await expect(page.getByTestId("job-quote")).toHaveCount(0);
  await expect(page.getByTestId("job-agreed-total")).toHaveCount(0);
  await shot(page, "quotes-job-tech");
});

test("slice 5.5: with Quotes required off, Add job is back and the quote pieces are hidden", async ({ page }) => {
  await asDana(`/rest/v1/money_settings?client_id=eq.${GR}`, "PATCH", { quotes_required: false });
  await signIn(page, PRIYA);
  await page.goto("/m/jobs");
  await expect(page.getByRole("button", { name: "Add job" })).toBeVisible({ timeout: 15_000 });
  await expect(page.getByTestId("jobs-new-quote")).toHaveCount(0);
  await openJob(page);
  await expect(page.getByRole("tab", { name: "Work orders" })).toBeVisible();
  await expect(page.getByRole("tab", { name: "Change orders" })).toHaveCount(0);
  await expect(page.getByTestId("job-quote")).toHaveCount(0);
  await shot(page, "quotes-off-job");
});
