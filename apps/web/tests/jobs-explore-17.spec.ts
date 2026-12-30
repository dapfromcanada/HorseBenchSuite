import { expect, test, type Page } from "@playwright/test";
import { api, resetDatabase, testPassword, tokenFor } from "./local";

/**
 * Explore fix #17 (Derek, 2026-12-30, "Yes, add the permit"; jobs SPEC "Explore fix #17").
 * Dana writes a new quote for job 1353's customer, site, machine and job type with a labour line, one
 * planned work order and a permit line (2 x $175.00), approves it and records it accepted, all through
 * money's own tables and functions. Then, on screen, she clicks Make job on the quote page and opens
 * the new job's Permits tab: the permit is there, with the line's words, cost $350.00, status Needed.
 * Changes the database: resets before and after.
 */

const DANA = "dana.whitfield@grandriver.test";
const PERMIT = "Electrical permit for the move";

let quoteId = "";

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
  const source = one(await asDana("/rest/v1/jobs?number=eq.1353&select=customer_id,site_id,equipment_id,job_type_id", "GET"));
  const quote = one(
    await asDana("/rest/v1/money_quotes", "POST", { ...source, title: "Move the press", style: "full" }),
  ) as { id: string };
  quoteId = quote.id;
  await asDana("/rest/v1/money_quote_lines", "POST", {
    quote_id: quoteId, kind: "labour", description: "Riggers", qty: 1, unit_price_cents: 900000,
  });
  await asDana("/rest/v1/money_quote_lines", "POST", {
    quote_id: quoteId, kind: "permit", description: PERMIT, qty: 2, unit_price_cents: 17500,
  });
  await asDana("/rest/v1/money_planned_work_orders", "POST", { quote_id: quoteId, title: "Rig and move", kind: "ours", position: 1 });
  await asDana("/rest/v1/rpc/money_approve_quote", "POST", { quote_id: quoteId });
  await asDana("/rest/v1/rpc/money_record_quote_answer", "POST", {
    quote_id: quoteId, accepted: true, by_name: "Pat Customer", answered_on: yesterday(), how: "phone",
  });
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

test("explore #17: Make job on a quote with a permit line puts that permit on the job's Permits tab as needed", async ({ page }) => {
  await signIn(page, DANA);
  await page.goto(`/m/money/quotes/${quoteId}`);
  await page.getByRole("button", { name: "Make job" }).click();
  await page.getByRole("dialog").getByRole("button", { name: "Make job" }).click();
  await page.waitForURL(/\/m\/jobs\/job\/[^/]+$/, { timeout: 15_000 });

  await page.getByRole("tab", { name: "Permits" }).click();
  const rows = page.getByTestId("permit-row");
  await expect(rows).toHaveCount(1, { timeout: 15_000 });
  await expect(rows.first()).toContainText(PERMIT);
  await expect(rows.first()).toContainText("$350.00");
  await expect(rows.first()).toContainText("Needed");
  await shot(page, "explore-17-job-permits");
});
