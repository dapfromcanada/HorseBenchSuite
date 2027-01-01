/**
 * Screenshot tests (GUI_Standards.md §12): Sign in, Forgot password, Set password, Home, Setup and
 * Business details (both as Dana, the admin); people's People, Person (Tom), Add certification and
 * Training matrix, and customers' Customers, Customer (Paris Plains Dairy), Add customer and
 * Import customers with a bad row, and jobs' Jobs (the first screen: a year of jobs), Job (1341,
 * open), Add job, Job types and Add job type (as Priya, office), scheduling's Schedule (Priya),
 * My schedule (Aaron, a tech), Schedule a job saved with a warning (Jordan for 1341, taken off
 * again after) and jobs' Mark done (1355), in
 * light and dark, on the desktop, tablet and phone projects. Each compares to its approved
 * image in screens.spec.ts-snapshots/. A difference fails. Update images only on purpose.
 * ai's Ask and Usage (slice o, Derek 2026-12-17) are taken as Dana with the AI service's test copy
 * (fake model); asking writes agent_log rows, which nobody can delete, so that test starts from a
 * freshly reset database.
 *
 * The seed's dates move with the day it loads (issued and expiry dates are offsets from the seed
 * day), so shown dates ("Nov 30, 2026") are masked; "Expires in 7 days" and the like are not.
 */
import { expect, test, type Locator, type Page } from "@playwright/test";
import { api, GRAND_RIVER_ID, OTHER_SHOP_ID, PEOPLE, recoveryLink, resetDatabase, testPassword, tokenFor } from "./local";

const TOM_ID = "d1000000-0000-4000-8000-000000000005";

/** Dates as the app shows them (GUI_Standards §10), e.g. "Nov 30, 2026". */
function dates(page: Page) {
  return [page.getByText(/\b[A-Z][a-z]{2} \d{1,2}, \d{4}\b/)];
}

/**
 * Audit D8 (2026-12-24): the Person page's Issued and Expires columns are as wide as their dates,
 * so a masked date that grows a digit ("Dec 30" to "Dec 31" doesn't, "Dec 9" to "Dec 10" does, and
 * letters differ in width) moved the columns by a pixel and the image passed or failed by the day.
 * Every shown date is first written as one fixed date, kept so after a redraw, then masked as before:
 * the layout no longer depends on the day the seed loaded. The overseer then moved People, Add
 * certification, the Permissions tab and the Training matrix to it too, then Job, Add job and the
 * Ask and Usage shots (2026-12-24): no screen test masks a date by its real text any more.
 */
async function fixedDates(page: Page) {
  await page.evaluate(() => {
    const date = /\b(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) \d{1,2}, \d{4}\b/g;
    // ai's allowance reset day ("Resets on February 1.") comes from the database's today, so no
    // browser clock can pin it (run 85: the month turned and 218 pixels differed).
    const resets = /\b([Rr]esets on) (?:January|February|March|April|May|June|July|August|September|October|November|December) \d{1,2}\b/g;
    const swap = () => {
      const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
      for (let n = walk.nextNode(); n; n = walk.nextNode()) {
        if (n.nodeValue && (date.test(n.nodeValue) || resets.test(n.nodeValue))) {
          const fixed = n.nodeValue.replace(date, "Jan 1, 2000").replace(resets, "$1 January 1");
          if (fixed !== n.nodeValue) n.nodeValue = fixed;
        }
        date.lastIndex = 0;
        resets.lastIndex = 0;
      }
    };
    swap();
    const w = window as unknown as { hbsFixedDateWatch?: MutationObserver };
    if (!w.hbsFixedDateWatch) {
      w.hbsFixedDateWatch = new MutationObserver(swap);
      w.hbsFixedDateWatch.observe(document.body, { subtree: true, childList: true, characterData: true });
    }
  });
  return dates(page);
}

/**
 * Stations' scan times ("Jan 1, 2027, 7:32 AM") move with the minute the seed loaded: the clock
 * part is written as one fixed time (kept so after a redraw); fixedDates then fixes the date part.
 */
async function fixedClockTimes(page: Page) {
  await page.evaluate(() => {
    const clock = /\b\d{1,2}:\d{2}\s?[AP]M\b/g;
    const swap = () => {
      const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
      for (let n = walk.nextNode(); n; n = walk.nextNode()) {
        if (n.nodeValue && clock.test(n.nodeValue)) {
          const fixed = n.nodeValue.replace(clock, "12:00 PM");
          if (fixed !== n.nodeValue) n.nodeValue = fixed;
        }
        clock.lastIndex = 0;
      }
    };
    swap();
    const w = window as unknown as { hbsClockWatch?: MutationObserver };
    if (!w.hbsClockWatch) {
      w.hbsClockWatch = new MutationObserver(swap);
      w.hbsClockWatch.observe(document.body, { subtree: true, childList: true, characterData: true });
    }
  });
}
async function customerId(name: string): Promise<string> {
  const r = await api(`/rest/v1/customers?select=id&name=eq.${encodeURIComponent(name)}`, { key: "service" });
  const rows = r.body as { id: string }[];
  expect(rows).toHaveLength(1);
  return rows[0]!.id;
}

// Scheduling's slice (j) helpers (their text, mailed 2026-12-07).
const MARCUS_ID = "d1000000-0000-4000-8000-000000000003";

/** Marcus's first scheduled job (seed), taken out on his tablet as Marcus (jobs_check_out). */
async function takeOutAsMarcus(): Promise<{ id: string; number: number; workOn: string }> {
  const r = await api(
    `/rest/v1/assignments?select=job_id,work_on,jobs!inner(number,status)&user_id=eq.${MARCUS_ID}&jobs.status=eq.scheduled&order=work_on.asc,job_id.asc&limit=1`,
    { key: "service" },
  );
  const rows = r.body as { job_id: string; work_on: string; jobs: { number: number } }[];
  expect(rows).toHaveLength(1);
  const token = await tokenFor(PEOPLE.marcus.email, testPassword());
  const out = await api("/rest/v1/rpc/jobs_check_out", {
    method: "POST", bearer: token, body: { job_id: rows[0]!.job_id, device_id: "tablet-playwright" },
  });
  expect(out.status, JSON.stringify(out.body)).toBe(200);
  return { id: rows[0]!.job_id, number: rows[0]!.jobs.number, workOn: rows[0]!.work_on };
}

/** Recall it again (as Priya) if it's still out, so later tests see the seed as it was. */
async function recallIfOut(jobIdValue: string): Promise<void> {
  const s = await api(`/rest/v1/jobs?select=status&id=eq.${jobIdValue}`, { key: "service" });
  if ((s.body as { status: string }[])[0]?.status !== "checked_out") return;
  const token = await tokenFor(PEOPLE.priya.email, testPassword());
  const r = await api("/rest/v1/rpc/scheduling_recall", {
    method: "POST", bearer: token, body: { job_id: jobIdValue, reason: "Playwright clean-up" },
  });
  expect(r.status, JSON.stringify(r.body)).toBeLessThan(300);
}

async function jobStatus(id: string): Promise<string> {
  const s = await api(`/rest/v1/jobs?select=status&id=eq.${id}`, { key: "service" });
  return (s.body as { status: string }[])[0]!.status;
}

const BAD_IMPORT = [
  "Customer,Contact,Phone,Email,Notes,Site,Street,City,Province,Postal code,Site notes",
  "Sample Farm,Sam Sample,519-555-0111,,,Main barn,1 Sample Rd,Paris,ON,N3L 0A1,",
  "Sample Farm,,,,,Back field,1 Sample Rd,Paris,ON,XYZ,",
].join("\r\n");

/** A Grand River job's id by its number (our side, service key, local only). */
async function jobId(number: number): Promise<string> {
  const r = await api(`/rest/v1/jobs?select=id&client_id=eq.d1000000-0000-4000-8000-000000000000&number=eq.${number}`, {
    key: "service",
  });
  const rows = r.body as { id: string }[];
  expect(rows).toHaveLength(1);
  return rows[0]!.id;
}

const JORDAN_ID = "d1000000-0000-4000-8000-000000000008";

/**
 * For the scheduling and Mark done screens (earlier approved images keep their masks): every shown
 * date ("Tue, Dec 8, 2026", "Dec 8, 2026") is replaced on the page by the word "[date]", so the
 * words around it (a refusal, a card's facts, a day heading) stay readable in the image while the
 * day it moves with doesn't. Returns what to mask: date fields (a real date) and error details.
 */
async function daysAndDateFields(page: Page) {
  await page.evaluate(() => {
    // Real month names only: "Pit 2, 1450 Haldimand Rd" (a site and a street number) isn't a date.
    const date = /\b(?:(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun), )?(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) \d{1,2}, \d{4}\b/g;
    const swap = () => {
      const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
      for (let n = walk.nextNode(); n; n = walk.nextNode()) {
        if (n.nodeValue && date.test(n.nodeValue)) n.nodeValue = n.nodeValue.replace(date, "[date]");
        date.lastIndex = 0;
      }
    };
    swap();
    // A redraw after this (my jobs reloads its list) would bring the real date back: keep swapping.
    const w = window as unknown as { hbsDateWatch?: MutationObserver };
    if (!w.hbsDateWatch) {
      w.hbsDateWatch = new MutationObserver(swap);
      w.hbsDateWatch.observe(document.body, { subtree: true, childList: true, characterData: true });
    }
  });
  // The error box's details hold the clock time it happened: always masked.
  return [page.locator('input[type="date"]'), page.getByTestId("error-details")];
}

/** Grand River's own date (America/Toronto) plus n days, as a date field wants it (YYYY-MM-DD). */
function shopDay(n: number): string {
  const today = new Intl.DateTimeFormat("en-CA", { timeZone: "America/Toronto" }).format(new Date());
  const [y, m, d] = today.split("-").map(Number);
  return new Date(Date.UTC(y!, m! - 1, d! + n)).toISOString().slice(0, 10);
}

/**
 * A whole-page shot. The app frame is one window tall and scrolls inside <main> (AppFrame), so
 * `fullPage` alone stops at the bottom of the window and a long page's lower half was never
 * checked (the Permissions page's certifications row, overseer 2026-12-24). For the shot only,
 * the frame grows to fit its page and <main> stops scrolling; a page shorter than the window
 * keeps its window-tall frame, so it looks the same as before.
 */
async function fullShot(page: Page, name: string, options: { mask?: Locator[] } = {}) {
  // Added to the page, not passed as toHaveScreenshot's `style`: that one is applied after the
  // page's height is measured, so the shot stayed one window tall (measured 2026-12-24).
  const grow = await page.addStyleTag({
    content: "[data-layout] { height: auto !important; min-height: 100dvh; } [data-layout] main { overflow: visible !important; }",
  });
  try {
    await expect(page).toHaveScreenshot(name, { fullPage: true, ...options });
  } finally {
    await grow.evaluate((el) => (el as Element).remove());
  }
}

const touch = () => test.info().project.name !== "screens-desktop";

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

// ---- slice 5.5 helpers: the seed's quotes (supabase/seed/data/quotes.json), service key, local only.

/** A Grand River quote's id by its number (seed: 1001 draft, 1002 approved, 1003 declined, 1004 accepted). */
async function quoteId(number: number): Promise<string> {
  const r = await api(`/rest/v1/money_quotes?select=id&client_id=eq.${GRAND_RIVER_ID}&number=eq.${number}`, { key: "service" });
  const rows = r.body as { id: string }[];
  expect(rows).toHaveLength(1);
  return rows[0]!.id;
}

/** The seed's change order CO-1 on a Grand River job, by the job's number (seed: 1347). */
async function changeOrderId(jobNumber: number): Promise<string> {
  const r = await api(`/rest/v1/money_change_orders?select=id&job_id=eq.${await jobId(jobNumber)}&number=eq.1`, { key: "service" });
  const rows = r.body as { id: string }[];
  expect(rows).toHaveLength(1);
  return rows[0]!.id;
}

// ---- inventory's slice (l) helper (their text, mailed 2026-12-09).

/** A Grand River part's id by its number (seed). */
async function partId(number: string): Promise<string> {
  const r = await api(
    `/rest/v1/inventory_items?select=id&client_id=eq.d1000000-0000-4000-8000-000000000000&part_number=eq.${encodeURIComponent(number)}`,
    { key: "service" },
  );
  const rows = r.body as { id: string }[];
  expect(rows).toHaveLength(1);
  return rows[0]!.id;
}

// ---- money's slice (l) helpers (their text, mailed 2026-12-09).

/** A Grand River invoice's id by its number (service key, local only). Seed: 2001-2325. */
async function invoiceId(number: number): Promise<string> {
  const r = await api(`/rest/v1/money_invoices?select=id&client_id=eq.${GRAND_RIVER_ID}&number=eq.${number}`, {
    key: "service",
  });
  const rows = r.body as { id: string }[];
  expect(rows).toHaveLength(1);
  return rows[0]!.id;
}

/**
 * The lowest-numbered Grand River job that's done with no invoice (the seed keeps 5 free for
 * these screens). Always the same one on a fresh seed.
 */
async function doneJobWithoutInvoice(): Promise<{ id: string; number: number }> {
  const jobs = await api(
    `/rest/v1/jobs?select=id,number&client_id=eq.${GRAND_RIVER_ID}&status=eq.done&order=number.asc`,
    { key: "service" },
  );
  const invoiced = await api(`/rest/v1/money_invoices?select=job_id&client_id=eq.${GRAND_RIVER_ID}`, { key: "service" });
  const used = new Set((invoiced.body as { job_id: string }[]).map((i) => i.job_id));
  const free = (jobs.body as { id: string; number: number }[]).filter((j) => !used.has(j.id));
  expect(free.length).toBeGreaterThan(0);
  return free[0]!;
}

/** A draft invoice for that job, made the real way (money_draft_from_job, as Priya). */
async function makeDraft(): Promise<{ id: string; jobNumber: number }> {
  const job = await doneJobWithoutInvoice();
  const token = await tokenFor(PEOPLE.priya.email, testPassword());
  const r = await api("/rest/v1/rpc/money_draft_from_job", { method: "POST", bearer: token, body: { job_id: job.id } });
  expect(r.status, JSON.stringify(r.body)).toBe(200);
  return { id: r.body as string, jobNumber: job.number };
}

/** Remove a draft again (its lines go with it), so the seed is as it was. Drafts have no number. */
async function deleteDraft(id: string): Promise<void> {
  const r = await api(`/rest/v1/money_invoices?id=eq.${id}&status=eq.draft`, { method: "DELETE", key: "service" });
  expect(r.status, JSON.stringify(r.body)).toBeLessThan(300);
}

for (const scheme of SCHEMES) {
  test.describe(`${scheme}`, () => {
    test.use({ colorScheme: scheme });

    test(`sign in (${scheme})`, async ({ page }) => {
      await page.goto("/sign-in");
      await settle(page, "screen-sign-in");
      await expect(page.getByRole("link", { name: /create account/i })).toHaveCount(0);
      await fullShot(page, `sign-in-${scheme}.png`);
    });

    test(`forgot password (${scheme})`, async ({ page }) => {
      await page.goto("/forgot-password");
      await settle(page, "screen-forgot-password");
      await fullShot(page, `forgot-password-${scheme}.png`);
    });

    test(`set password (${scheme})`, async ({ page }) => {
      await page.goto(await recoveryLink(PEOPLE.priya.email));
      await settle(page, "screen-set-password");
      await expect(page.getByLabel("New password", { exact: true })).toBeVisible();
      await fullShot(page, `set-password-${scheme}.png`);
    });

    test(`setup list (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.dana.email);
      await page.goto("/setup");
      await settle(page, "screen-setup");
      await expect(page.getByTestId("setup-status-foundation")).toHaveText("Done");
      await fullShot(page, `setup-${scheme}.png`);
    });

    // Settings, Permissions (Phase 5 slice 5.1): foundation's screen on the shell route, as Dana,
    // with the seed's shop defaults (tech see_cost Off, the rest Default).
    test(`settings permissions (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.dana.email);
      await page.goto("/settings/permissions");
      await settle(page, "screen-role-permissions");
      await expect(page.getByTestId("perm-stock")).toBeVisible();
      await expect(page.locator("#perm-see_cost-tech")).toHaveValue("off");
      await fullShot(page, `settings-permissions-${scheme}.png`);
    });

    // Settings, Work orders (Phase 5 slice 5.2): the shell's screen, as Dana; on by default.
    test(`work orders setting (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.dana.email);
      await page.goto("/setup");
      await settle(page, "screen-setup");
      await page.getByTestId("setup-work-orders-link").click();
      await settle(page, "screen-work-orders-setting");
      await expect(page.getByLabel("Use work orders")).toBeChecked();
      await fullShot(page, `work-orders-setting-${scheme}.png`);
    });

    // Settings (slice 5.4, the overseer's choice B): the links this person may use. Dana (admin):
    // Vendors, Permissions, Work orders. Priya (office, `vendors`): Vendors only.
    test(`settings admin (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.dana.email);
      await page.goto("/settings");
      await settle(page, "screen-settings");
      await expect(page.getByTestId("settings-work-orders-link")).toBeVisible();
      await fullShot(page, `settings-admin-${scheme}.png`);
    });

    test(`settings office (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/settings");
      await settle(page, "screen-settings");
      await expect(page.getByTestId("settings-vendors-link")).toBeVisible();
      await fullShot(page, `settings-office-${scheme}.png`);
    });

    test(`business details (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.dana.email);
      await page.goto("/setup/business-details");
      await settle(page, "screen-business-details");
      await expect(page.getByLabel("Legal name")).toHaveValue("Grand River Machine & Repair Ltd.");
      await fullShot(page, `business-details-${scheme}.png`);
    });

    test(`people (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/people");
      await settle(page, "screen-people");
      await expect(page.getByText("Tom Kowalczyk").first()).toBeVisible();
      await fullShot(page, `people-${scheme}.png`, { mask: await fixedDates(page) });
    });

    test(`person (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto(`/m/people/person/${TOM_ID}`);
      await settle(page, "screen-person");
      await expect(page.getByText("Lockout/tagout").first()).toBeVisible();
      await fullShot(page, `person-${scheme}.png`, { mask: await fixedDates(page) });
    });

    test(`add certification (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto(`/m/people/person/${TOM_ID}/add`);
      await settle(page, "screen-cert-form");
      await expect(page.locator("#cert-kind")).toBeVisible();
      await fullShot(page, `cert-form-${scheme}.png`, { mask: await fixedDates(page) });
    });

    // People's slice 5.1 screens, as Dana (the admin): Tom's Person page with the admin's action
    // buttons, its Permissions tab, and Invite person. Nothing is saved.
    test(`person, an admin's buttons (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.dana.email);
      await page.goto(`/m/people/person/${TOM_ID}`);
      await settle(page, "screen-person");
      await expect(page.getByText("Lockout/tagout").first()).toBeVisible();
      await expect(page.getByRole("button", { name: "Change role" })).toBeVisible();
      await fullShot(page, `person-admin-${scheme}.png`, { mask: await fixedDates(page) });
    });

    test(`person, the Permissions tab (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.dana.email);
      await page.goto(`/m/people/person/${TOM_ID}`);
      await settle(page, "screen-person");
      await page.getByRole("tab", { name: "Permissions" }).click();
      await expect(page.getByRole("tab", { name: "Permissions" })).toHaveAttribute("aria-selected", "true");
      await expect(page.getByTestId("permission-row").first()).toBeVisible();
      await fullShot(page, `person-permissions-${scheme}.png`, { mask: await fixedDates(page) });
    });

    test(`invite person (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.dana.email);
      await page.goto("/m/people/invite");
      await settle(page, "screen-invite");
      await expect(page.locator("#invite-email")).toBeVisible();
      await fullShot(page, `invite-person-${scheme}.png`);
    });

    test(`training matrix (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/people/matrix");
      await settle(page, "screen-matrix");
      await expect(page.getByText("Tom Kowalczyk").first()).toBeVisible();
      await fullShot(page, `matrix-${scheme}.png`, { mask: await fixedDates(page) });
    });

    test(`customers (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/customers");
      await settle(page, "screen-customers");
      await expect(page.getByText("Paris Plains Dairy").first()).toBeVisible();
      await fullShot(page, `customers-${scheme}.png`);
    });

    test(`customer (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto(`/customers/${await customerId("Paris Plains Dairy")}`);
      await settle(page, "screen-customer");
      await expect(page.getByText("Main barn").first()).toBeVisible();
      await fullShot(page, `customer-${scheme}.png`);
    });

    test(`add customer (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/customers/new");
      await settle(page, "screen-customer-form");
      await expect(page.getByLabel("Customer name")).toBeVisible();
      await fullShot(page, `customer-form-${scheme}.png`);
    });

    test(`import customers, a bad row (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/customers/import");
      await settle(page, "screen-import");
      await page.locator("#import-file").setInputFiles({ name: "customers.csv", mimeType: "text/csv", buffer: Buffer.from(BAD_IMPORT) });
      await expect(page.getByTestId("import-row")).toHaveCount(2);
      await expect(page.getByRole("button", { name: /^Import \d/ })).toHaveCount(0);
      await fullShot(page, `import-bad-row-${scheme}.png`);
    });

    test(`jobs (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/jobs");
      await settle(page, "screen-jobs");
      const touch = test.info().project.name !== "screens-desktop";
      await expect(page.getByTestId(touch ? "job-card" : "job-row").first()).toContainText("1360");
      // 360 jobs: the first screen only, not the whole year.
      await expect(page).toHaveScreenshot(`jobs-${scheme}.png`, { mask: await daysAndDateFields(page) });
    });

    test(`job (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto(`/m/jobs/job/${await jobId(1341)}`);
      await settle(page, "screen-job");
      await expect(page.getByTestId("job-description")).toHaveText("Manual machining: Roller conveyor R-12");
      await fullShot(page, `job-${scheme}.png`, { mask: await fixedDates(page) });
    });

    // The Work order page (overseer 2027-01-01): job 1001's work order 1 as Dana, its Details tab
    // and stations' Scans tab (Tom's start at Bay 2, seeded an hour before the seed loads), and
    // Other Shop's job 1005 work order 1 as Olive, where Stations is off and no Scans tab shows.
    test(`work order and its scans (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.dana.email);
      await page.goto(`/m/jobs/job/${await jobId(1001)}/work-orders/1`);
      await settle(page, "screen-work-order");
      await expect(page.getByRole("tab", { name: "Scans", exact: true })).toBeVisible();
      await fullShot(page, `work-order-${scheme}.png`, { mask: await fixedDates(page) });

      await page.getByRole("tab", { name: "Scans", exact: true }).click();
      const scans = page.getByTestId("work-order-scans");
      await expect(scans.getByTestId(touch() ? "scan-card" : "scan-row")).toHaveCount(1);
      await expect(scans).toContainText("Tom Kowalczyk");
      // Every date and clock time is written as fixed text, not masked: on touch the card's one facts
      // line holds the time and the station, and a mask hid "Bay 2" (stations' scan-card fix, 0b2b3a4).
      await fixedClockTimes(page);
      await fixedDates(page);
      await expect(scans).toContainText("Bay 2");
      await fullShot(page, `work-order-scans-${scheme}.png`);
    });

    test(`work order, Stations off (${scheme})`, async ({ page }) => {
      const r = await api(`/rest/v1/jobs?select=id&client_id=eq.${OTHER_SHOP_ID}&number=eq.1005`, { key: "service" });
      const rows = r.body as { id: string }[];
      expect(rows).toHaveLength(1);
      await signInAs(page, PEOPLE.olive.email);
      await page.goto(`/m/jobs/job/${rows[0]!.id}/work-orders/1`);
      await settle(page, "screen-work-order");
      await expect(page.getByRole("tab", { name: "Details", exact: true })).toBeVisible();
      await expect(page.getByRole("tab", { name: "Scans", exact: true })).toHaveCount(0);
      await fullShot(page, `work-order-other-shop-${scheme}.png`, { mask: await fixedDates(page) });
    });
    test(`add job (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/jobs/new");
      await settle(page, "screen-job-form");
      await expect(page.getByRole("button", { name: "Save job" })).toBeVisible();
      await fullShot(page, `job-form-${scheme}.png`, { mask: await fixedDates(page) });
    });

    test(`job types (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/jobs/types");
      await settle(page, "screen-job-types");
      const touch = test.info().project.name !== "screens-desktop";
      await expect(page.getByTestId(touch ? "job-type-card" : "job-type-row")).toHaveCount(9);
      await fullShot(page, `job-types-${scheme}.png`);
    });

    test(`add job type (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/jobs/types/new");
      await settle(page, "screen-job-type-form");
      await expect(page.getByTestId("type-certifications")).toBeVisible();
      await fullShot(page, `job-type-form-${scheme}.png`);
    });

    test(`schedule (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/scheduling");
      await settle(page, "screen-schedule");
      // The week from today: the seed's jobs 1355 (today+2), 1359 (today+3), 1354 (today+6).
      await expect(page.getByTestId(touch() ? "schedule-card" : "schedule-row")).toHaveCount(3);
      await fullShot(page, `schedule-${scheme}.png`, { mask: await daysAndDateFields(page) });
    });

    test(`my schedule, a tech (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.aaron.email);
      await page.goto("/m/scheduling");
      await settle(page, "screen-schedule");
      // Aaron's own week: 1355 (today+2) and 1359 (today+3), read-only.
      await expect(page.getByTestId(touch() ? "schedule-card" : "schedule-row")).toHaveCount(2);
      await expect(page.getByRole("link", { name: /schedule a job|move/i })).toHaveCount(0);
      await fullShot(page, `my-schedule-${scheme}.png`, { mask: await daysAndDateFields(page) });
    });

    test(`schedule a job, saved with a warning (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      const job = await jobId(1341);
      await page.goto(`/m/scheduling/job/${job}`);
      await settle(page, "screen-schedule-form");
      // Job 1341 needs Manual machining; Jordan Price has no certifications. Slice 5.2
      // (certifications warn, never block): it saves, and the warning says it word for word.
      await page.locator("#schedule-day").fill(shopDay(2));
      await page.locator("#schedule-everyone").check();
      await page.locator("#schedule-person").selectOption(JORDAN_ID);
      try {
        await page.getByRole("button", { name: "Save schedule" }).click();
        const warnings = page.getByTestId("schedule-warnings");
        await expect(warnings).toContainText("Saved.");
        await expect(warnings).toContainText("Warning: Jordan Price can't do this job on");
        await expect(warnings).toContainText("missing Manual machining");
        await expect(page.getByTestId("error-message")).toHaveCount(0);
        await fullShot(page, `schedule-form-warning-${scheme}.png`, { mask: await daysAndDateFields(page) });
      } finally {
        // Job 1341 is open in the seed: take it off the schedule again, so later tests see today's data.
        const token = await tokenFor(PEOPLE.priya.email, testPassword());
        const r = await api("/rest/v1/rpc/scheduling_unassign", { method: "POST", bearer: token, body: { job_id: job } });
        expect([200, 204], JSON.stringify(r.body)).toContain(r.status);
      }
    });

    test(`mark done (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto(`/m/jobs/job/${await jobId(1355)}/done`);
      await settle(page, "screen-mark-done");
      await expect(page.getByTestId("mark-done-assigned")).toContainText("Aaron Little");
      await fullShot(page, `mark-done-${scheme}.png`, { mask: await daysAndDateFields(page) });
    });

    // Scheduling's slice (j) screens (their text, mailed 2026-12-07): the Out badge, Move refused
    // while out, the Recall dialog. Each takes Marcus's first scheduled job out and recalls it after.
    test(`schedule, a job out on a tablet (${scheme})`, async ({ page }) => {
      const job = await takeOutAsMarcus();
      try {
        await signInAs(page, PEOPLE.priya.email);
        await page.goto("/m/scheduling");
        await settle(page, "screen-schedule");
        await page.locator("#schedule-from").fill(job.workOn);
        await expect(page.getByTestId("schedule-out")).toHaveCount(1);
        await expect(page.getByTestId("schedule-out")).toHaveText("Out");
        await fullShot(page, `schedule-out-${scheme}.png`, { mask: await daysAndDateFields(page) });
      } finally {
        await recallIfOut(job.id);
      }
    });

    test(`move refused while out (${scheme})`, async ({ page }) => {
      const job = await takeOutAsMarcus();
      try {
        await signInAs(page, PEOPLE.priya.email);
        await page.goto(`/m/scheduling/job/${job.id}`);
        await settle(page, "screen-schedule-form");
        await expect(page.getByTestId("screen-schedule-form")).toContainText("This job is out on Marcus Bell's tablet. Recall it first.");
        await expect(page.getByRole("button", { name: "Save schedule" })).toHaveCount(0);
        await fullShot(page, `schedule-form-out-${scheme}.png`, { mask: await daysAndDateFields(page) });
      } finally {
        await recallIfOut(job.id);
      }
    });

    test(`recall dialog (${scheme})`, async ({ page }) => {
      const job = await takeOutAsMarcus();
      try {
        await signInAs(page, PEOPLE.priya.email);
        await page.goto(`/m/jobs/job/${job.id}`);
        await settle(page, "screen-job");
        await page.getByRole("button", { name: "Recall", exact: true }).click();
        const dialog = page.getByTestId("confirm-dialog");
        await expect(dialog).toContainText(`Recall job ${job.number} from Marcus Bell's tablet?`);
        // Blank reason: refused, dialog stays open, still out.
        await dialog.getByRole("button", { name: "Recall", exact: true }).click();
        await expect(dialog).toContainText("Say why you're recalling it.");
        await fullShot(page, `recall-blank-${scheme}.png`, { mask: await daysAndDateFields(page) });
        // Keep it out: closes, nothing changes.
        await dialog.getByRole("button", { name: "Keep it out" }).click();
        await expect(dialog).toHaveCount(0);
        expect(await jobStatus(job.id)).toBe("checked_out");
        // Recall with a reason: back to scheduled.
        await page.getByRole("button", { name: "Recall", exact: true }).click();
        await page.getByLabel("Reason").fill("Customer moved the visit");
        await page.getByTestId("confirm-dialog").getByRole("button", { name: "Recall", exact: true }).click();
        await expect(page.getByTestId("confirm-dialog")).toHaveCount(0);
        await expect.poll(() => jobStatus(job.id)).toBe("scheduled");
      } finally {
        await recallIfOut(job.id);
      }
    });

    // ---- jobs' field screens (jobs SPEC Phase 2 Tests row "Screens: Field screens"), written by
    // jobs to sit inside the `for (const scheme of SCHEMES) { test.describe(...) }` block. Uses
    // this file's signInAs, settle, daysAndDateFields, jobId and recallIfOut. Same screens as
    // Derek's approved tablet-my-jobs, phone-my-jobs, tablet-job and tablet-finish-dialog
    // (2026-12-07). Tom Kowalczyk has one scheduled job in the seed, 1354; the take-out is
    // undone in a finally with the real recall, so 1354 is Scheduled again, same person and day.
    // Nothing day-dependent is left unmasked: dates read "[date]", the date box is masked; these
    // screens show no device id or sync time.

    test(`my jobs, a tech (${scheme})`, async ({ page }) => {
      const project = test.info().project.name;
      test.skip(project === "screens-desktop", "a field screen: tablet and phone");
      await signInAs(page, "tom.kowalczyk@grandriver.test");
      await page.goto("/m/jobs/tablet");
      await settle(page, "screen-my-jobs");
      await expect(page.getByTestId("offline-banner")).toHaveText(/Online/);
      if (project === "screens-phone") {
        await expect(page.getByTestId("use-tablet")).toHaveText("Use a tablet to take a job out. On a phone, mark it done online.");
        await expect(page.getByRole("button", { name: "Take out" })).toHaveCount(0);
      } else {
        await expect(page.getByTestId("scheduled-job-card")).toHaveCount(1);
        await expect(page.getByTestId("scheduled-job-card")).toContainText("1354");
        await expect(page.getByRole("button", { name: "Take out" })).toBeVisible();
      }
      await fullShot(page, `my-jobs-${scheme}.png`, { mask: await daysAndDateFields(page) });
    });

    test(`the job on the tablet (${scheme})`, async ({ page }) => {
      test.skip(test.info().project.name !== "screens-tablet", "taking a job out is for a tablet");
      const id = await jobId(1354);
      await signInAs(page, "tom.kowalczyk@grandriver.test");
      await page.goto("/m/jobs/tablet");
      await settle(page, "screen-my-jobs");
      try {
        await page.getByTestId("scheduled-job-card").filter({ hasText: "1354" }).getByRole("button", { name: "Take out" }).click();
        await settle(page, "screen-tablet-job");
        await expect(page.getByText("Conveyor belt replacement").first()).toBeVisible();
        await expect(page.getByTestId("offline-banner")).toHaveText(/Online/);
        await fullShot(page, `tablet-job-${scheme}.png`, { mask: await daysAndDateFields(page) });

        await page.getByRole("button", { name: "Finish job" }).click();
        const dialog = page.getByRole("dialog");
        await expect(dialog).toContainText("Finish job 1354?");
        await expect(dialog.getByLabel("Done day")).toBeVisible();
        await expect(page).toHaveScreenshot(`tablet-finish-${scheme}.png`, { mask: await daysAndDateFields(page) });
        await dialog.getByRole("button", { name: "Keep working" }).click();
        await expect(dialog).toHaveCount(0);
      } finally {
        await recallIfOut(id);
        expect(await jobStatus(id)).toBe("scheduled");
      }
    });

    test(`home (${scheme})`, async ({ page }) => {
      await page.goto("/sign-in");
      await page.getByLabel("Email").fill(PEOPLE.priya.email);
      await page.getByLabel("Password").fill(testPassword());
      await page.getByRole("button", { name: "Sign in" }).click();
      await settle(page, "screen-home");
      await fullShot(page, `home-${scheme}.png`);
    });

    // ---- inventory's Parts screens (inventory SPEC Phase 3, Screens), written by inventory (slice (l)).

    test(`parts (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/inventory");
      await settle(page, "screen-parts");
      await expect(page.getByRole("heading", { name: "Parts" })).toBeVisible();
      await expect(page.getByTestId(touch() ? "part-card" : "part-row")).toHaveCount(46); // 40 + the 6 parts for Pump cart PC-1 (manufacturing seed)
      await expect(page.getByTestId("part-out")).toHaveCount(5); // 3 + PC-1 and PC-FRAME (none made yet)
      await expect(page.getByTestId("part-low")).toHaveCount(6);
      await fullShot(page, `parts-${scheme}.png`);
    });

    test(`parts, a search and a scan (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/inventory");
      await settle(page, "screen-parts");
      await page.locator("#parts-search").fill("seal kit");
      // 4, not 3: "seal" also matches part number SEAL-ORK and "kit" its name "O-ring kit, metric".
      // Each word may be in number, name or barcode (never category): Derek, 2026-12-09.
      await expect(page.getByTestId(touch() ? "part-card" : "part-row")).toHaveCount(4);
      await fullShot(page, `parts-search-${scheme}.png`);
      // A scanner types and presses Enter: one exact match opens the part.
      await page.locator("#parts-search").fill("SK-220");
      await page.locator("#parts-search").press("Enter");
      await settle(page, "screen-part");
      await expect(page.getByRole("heading", { name: "SK-220" })).toBeVisible();
    });

    test(`part (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto(`/m/inventory/part/${await partId("FST-ANCH-12")}`);
      await settle(page, "screen-part");
      await expect(page.getByTestId("part-on-hand")).toHaveText("5");
      await expect(page.getByTestId("part-job")).toHaveCount(2); // jobs 1350 (1) and 1351 (2)
      await fullShot(page, `part-${scheme}.png`);
      await page.getByRole("tab", { name: "History" }).click();
      await expect(page.getByTestId("part-move").first()).toBeVisible();
      await fullShot(page, `part-history-${scheme}.png`, { mask: await daysAndDateFields(page) });
    });

    test(`receive and count (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto(`/m/inventory/part/${await partId("HYD-OIL-46")}`);
      await settle(page, "screen-part");
      await page.getByRole("button", { name: "Receive", exact: true }).click();
      await expect(page.getByTestId("confirm-dialog")).toContainText("Receive HYD-OIL-46");
      await expect(page).toHaveScreenshot(`receive-${scheme}.png`);
      await page.getByTestId("confirm-dialog").getByRole("button", { name: "Cancel" }).click();
      await page.getByRole("button", { name: "Count", exact: true }).click();
      const dialog = page.getByTestId("confirm-dialog");
      await dialog.getByLabel("Counted on the shelf (L)").fill("170");
      await dialog.getByRole("button", { name: "Save count" }).click();
      await expect(dialog.getByTestId("error-message")).toHaveText("Say why the count changed.");
      await expect(page).toHaveScreenshot(`count-no-reason-${scheme}.png`, { mask: await daysAndDateFields(page) });
      await dialog.getByRole("button", { name: "Cancel" }).click();
      await expect(page.getByTestId("part-on-hand")).toHaveText("180 L");
    });

    test(`add part (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/inventory/new");
      await settle(page, "screen-part-form");
      await expect(page.getByRole("button", { name: "Save part" })).toBeVisible();
      await fullShot(page, `part-form-${scheme}.png`);
    });

    test(`stock locations, the setup step (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.dana.email);
      await page.goto("/m/inventory/setup");
      await settle(page, "screen-parts-setup");
      // Shop and the seed's Truck 2 (slice 5.8, shelf.json).
      await expect(page.getByTestId(touch() ? "location-card" : "location-row")).toHaveCount(2);
      await fullShot(page, `parts-setup-${scheme}.png`);
    });

    test(`import parts, a file with problems (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/inventory/import");
      await settle(page, "screen-parts-import");
      await expect(page.getByRole("heading", { name: "Import parts" })).toBeVisible();
      await fullShot(page, `parts-import-${scheme}.png`);
      await page.locator("#import-file").setInputFiles({
        name: "parts.csv",
        mimeType: "text/csv",
        buffer: Buffer.from(
          "Part number,Name,Unit,Cost,On hand,Location\r\n" +
            "IMP-1,Imported bearing,each,6.50,10,Shop\r\n" +
            "SK-220,Duplicate,box,abc,1,Van\r\n",
        ),
      });
      await expect(page.getByTestId("import-row")).toHaveCount(2);
      await expect(page.getByText("Part number SK-220 is already used.", { exact: false })).toBeVisible();
      await expect(page.getByRole("button", { name: /^Import \d+ part/ })).toHaveCount(0);
      await fullShot(page, `parts-import-preview-${scheme}.png`);
    });

    // ---- money's screens (money SPEC Phase 3, Screens), written by money (slice (l)).

    test(`invoices (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/money");
      await settle(page, "screen-invoices");
      await expect(page.getByText("2325").first()).toBeVisible();
      // 325 invoices: the first screen only.
      await expect(page).toHaveScreenshot(`invoices-${scheme}.png`, { mask: await daysAndDateFields(page) });
    });

    test(`invoice, paid (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto(`/m/money/invoice/${await invoiceId(2325)}`);
      await settle(page, "screen-invoice");
      await expect(page.getByTestId("invoice-status")).toHaveText("Paid");
      await expect(page.getByTestId("invoice-balance")).toHaveText("$0.00");
      await fullShot(page, `invoice-paid-${scheme}.png`, { mask: await daysAndDateFields(page) });
    });

    test(`print invoice (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto(`/m/money/invoice/${await invoiceId(2325)}/print`);
      await settle(page, "screen-invoice-print");
      await expect(page.getByTestId("print-balance")).toContainText("$0.00");
      await fullShot(page, `invoice-print-${scheme}.png`, { mask: await daysAndDateFields(page) });
    });

    test(`invoice, draft and the Approve dialog (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      const draft = await makeDraft();
      try {
        await page.goto(`/m/money/invoice/${draft.id}`);
        await settle(page, "screen-invoice");
        await expect(page.getByTestId("invoice-status")).toHaveText("Draft");
        await expect(page.getByRole("button", { name: "Approve" })).toBeVisible();
        await fullShot(page, `invoice-draft-${scheme}.png`, { mask: await daysAndDateFields(page) });

        await page.getByRole("button", { name: "Approve" }).click();
        const dialog = page.getByTestId("confirm-dialog");
        await expect(dialog).toContainText(/Approve invoice for .+, \$[\d,]+\.\d\d\?/);
        await expect(dialog).toContainText("It gets the next number and can't be changed after.");
        await expect(page).toHaveScreenshot(`invoice-approve-${scheme}.png`, { mask: await daysAndDateFields(page) });
        await dialog.getByRole("button").filter({ hasNotText: "Approve" }).click();
        await expect(dialog).toHaveCount(0);
        await expect(page.getByTestId("invoice-status")).toHaveText("Draft");
      } finally {
        await deleteDraft(draft.id);
      }
    });

    test(`add line (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      const draft = await makeDraft();
      try {
        await page.goto(`/m/money/invoice/${draft.id}/line/new`);
        await settle(page, "screen-invoice-line");
        await expect(page.getByLabel("Unit price ($)")).toBeVisible();
        await fullShot(page, `invoice-line-form-${scheme}.png`, { mask: await daysAndDateFields(page) });
      } finally {
        await deleteDraft(draft.id);
      }
    });

    test(`money settings (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/money/settings");
      await settle(page, "screen-money-settings");
      await expect(page.getByLabel("Next invoice number")).toHaveValue("2326");
      await fullShot(page, `money-settings-${scheme}.png`);
    });

    // ---- money's quote and change-order screens (slice 5.5, money's routes note 2026-12-21), on the
    // seed's quotes (supabase/seed/data/quotes.json): Q-1001 draft, Q-1004 accepted with its
    // document, and CO-1 on job 1347. Nothing here saves anything.

    test(`quotes (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/money/quotes");
      await settle(page, "screen-quotes");
      await expect(page.getByTestId(touch() ? "quote-card" : "quote-row").first()).toBeVisible();
      await fullShot(page, `quotes-${scheme}.png`, { mask: await daysAndDateFields(page) });
    });

    test(`new quote (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/money/quotes/new");
      await settle(page, "screen-quote-form");
      await fullShot(page, `quote-form-${scheme}.png`, { mask: await daysAndDateFields(page) });
    });

    test(`quote, draft, as an admin (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.dana.email);
      await page.goto(`/m/money/quotes/${await quoteId(1001)}`);
      await settle(page, "screen-quote");
      await expect(page.getByTestId("quote-status")).toContainText("Draft");
      await expect(page.getByRole("button", { name: "Approve to send" })).toBeVisible();
      await fullShot(page, `quote-draft-${scheme}.png`, { mask: await daysAndDateFields(page) });
    });

    test(`quote, accepted (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto(`/m/money/quotes/${await quoteId(1004)}`);
      await settle(page, "screen-quote");
      await expect(page.getByTestId("quote-status")).toContainText("Accepted");
      await expect(page.getByRole("button", { name: "Make job" })).toBeVisible();
      await fullShot(page, `quote-accepted-${scheme}.png`, { mask: await daysAndDateFields(page) });
    });

    test(`quote line form (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto(`/m/money/quotes/${await quoteId(1001)}/line/new`);
      await settle(page, "screen-quote-line");
      await fullShot(page, `quote-line-form-${scheme}.png`, { mask: await daysAndDateFields(page) });
    });

    test(`quote expected work order form (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto(`/m/money/quotes/${await quoteId(1001)}/work-order/new`);
      await settle(page, "screen-quote-work-order");
      await fullShot(page, `quote-work-order-form-${scheme}.png`, { mask: await daysAndDateFields(page) });
    });

    test(`print quote (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto(`/m/money/quotes/${await quoteId(1004)}/print`);
      await settle(page, "screen-quote-print");
      await expect(page.getByText("$9,030").first()).toBeVisible();
      await fullShot(page, `quote-print-${scheme}.png`, { mask: await daysAndDateFields(page) });
    });

    test(`change order (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto(`/m/money/change-orders/${await changeOrderId(1347)}`);
      await settle(page, "screen-quote");
      await expect(page.getByTestId("quote-status")).toContainText("Approved");
      await fullShot(page, `change-order-${scheme}.png`, { mask: await daysAndDateFields(page) });
    });

    test(`new change order (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto(`/m/money/job/${await jobId(1347)}/change-order/new`);
      await settle(page, "screen-quote-form");
      await fullShot(page, `change-order-form-${scheme}.png`, { mask: await daysAndDateFields(page) });
    });

    test(`job, done, Make invoice (${scheme})`, async ({ page }) => {
      // money's piece on jobs' Job page; needs jobs' slice (l) Job page in too.
      await signInAs(page, PEOPLE.priya.email);
      const job = await doneJobWithoutInvoice();
      await page.goto(`/m/jobs/job/${job.id}`);
      await settle(page, "screen-job");
      await expect(page.getByTestId("make-invoice")).toHaveText("Make invoice");
      await fullShot(page, `job-make-invoice-${scheme}.png`, { mask: await daysAndDateFields(page) });
    });

    // ---- jobs' slice (l) screens (jobs SPEC Phase 3), written by jobs to sit inside the same
    // `for (const scheme of SCHEMES) { test.describe(...) }` block as the field screens. Uses this
    // file's signInAs, settle, daysAndDateFields, jobId, recallIfOut and jobStatus.
    // NEW images, not yet approved by Derek: tablet-parts-<scheme> (tablet only) and
    // job-parts-<scheme> (all three sizes).
    // Seed facts: 1354 (Tom, scheduled) has no parts allocated, so its tab shows "No parts on this
    // job." and Add part. 1350 (Aaron, out) holds FST-ANCH-12 x 1: inventory's tab with no
    // buttons (out). Nothing is changed in the database except 1354's take-out, undone in finally.

    test(`the tablet's Parts tab (${scheme})`, async ({ page }) => {
      test.skip(test.info().project.name !== "screens-tablet", "taking a job out is for a tablet");
      const id = await jobId(1354);
      await signInAs(page, "tom.kowalczyk@grandriver.test");
      await page.goto("/m/jobs/tablet");
      await settle(page, "screen-my-jobs");
      try {
        await page.getByTestId("scheduled-job-card").filter({ hasText: "1354" }).getByRole("button", { name: "Take out" }).click();
        await settle(page, "screen-tablet-job");
        await page.getByRole("tab", { name: "Parts", exact: true }).click();
        const tab = page.getByTestId("tablet-parts");
        await expect(tab).toContainText("No parts on this job.");
        await expect(page.getByTestId("tablet-part-add").getByLabel("Part")).toBeVisible();
        await expect(page.getByTestId("tablet-part-add").getByRole("button", { name: "Add part" })).toBeVisible();
        await fullShot(page, `tablet-parts-${scheme}.png`, { mask: await daysAndDateFields(page) });
      } finally {
        await recallIfOut(id);
        expect(await jobStatus(id)).toBe("scheduled");
      }
    });

    test(`the Job page's Parts tab (${scheme})`, async ({ page }) => {
      const id = await jobId(1350);
      await signInAs(page, "priya.raman@grandriver.test");
      await page.goto(`/m/jobs/job/${id}`);
      await settle(page, "screen-job");
      await page.getByRole("tab", { name: "Parts", exact: true }).click();
      const parts = page.getByTestId("job-parts");
      await expect(parts).toContainText("FST-ANCH-12");
      await expect(parts.getByRole("button")).toHaveCount(0); // out: frozen
      // Wait for the part's own row (desktop) or card (tablet, phone), then put the page at the same
      // place every run. The click above scrolls the page by an amount that depends on timing (overseer
      // run 52, phone: the shot sat higher, the card below the fold). Only the phone's page scrolls
      // here; the approved phone image sits 50px above the bottom (measured: 0 pixels differ).
      await expect(parts.getByTestId(/^job-parts-(row|card)$/).first()).toContainText("FST-ANCH-12");
      const fromBottom = test.info().project.name === "screens-phone" ? 50 : 0;
      await page.evaluate((up) => {
        for (const el of [document.scrollingElement, ...Array.from(document.querySelectorAll("main"))]) {
          if (el && el.scrollHeight > el.clientHeight) el.scrollTop = el.scrollHeight - el.clientHeight - up;
        }
      }, fromBottom);
      await fullShot(page, `job-parts-${scheme}.png`, { mask: await daysAndDateFields(page) });
    });

    // ai's slice (o): Ask (before a question, answered with "How I got this" open, offline) and the
    // admin's Usage, as Dana. agent_log rows can't be deleted (ai's rule), so start from the seed.
    test(`Ask and Usage (${scheme})`, async ({ page, context }) => {
      test.setTimeout(400_000);
      resetDatabase();
      const OPEN_JOBS = "How many open jobs are there?";
      await signInAs(page, PEOPLE.dana.email);
      await page.goto("/m/ai");
      await settle(page, "screen-ai-ask");
      await expect(page.getByTestId("ai-past")).toBeVisible();
      await expect(page.getByTestId("ai-used")).toBeVisible();
      await fullShot(page, `ask-empty-${scheme}.png`, { mask: await fixedDates(page) });

      await page.getByLabel("Your question").fill(OPEN_JOBS);
      await page.getByRole("button", { name: "Ask", exact: true }).click();
      await expect(page.getByTestId("ai-answer")).toContainText("The answer is");
      await page.getByRole("button", { name: "How I got this" }).click();
      await expect(page.getByTestId("ai-how")).toBeVisible();
      await expect(page.getByTestId("ai-past")).toContainText(OPEN_JOBS);
      await page.evaluate(() => document.fonts.ready);
      await fullShot(page, `ask-answered-${scheme}.png`, { mask: await fixedDates(page) });

      await page.getByRole("button", { name: "See usage" }).click();
      await settle(page, "screen-ai-usage");
      await expect(page.getByTestId("screen-ai-usage")).toContainText(PEOPLE.dana.name);
      await fullShot(page, `usage-admin-${scheme}.png`, { mask: await fixedDates(page) });

      await page.getByRole("button", { name: "Back to Ask" }).click();
      await settle(page, "screen-ai-ask");
      await context.setOffline(true);
      try {
        await expect(page.getByText("Asking needs a connection.")).toBeVisible();
        await page.evaluate(() => document.fonts.ready);
        await fullShot(page, `ask-offline-${scheme}.png`, { mask: await fixedDates(page) });
      } finally {
        await context.setOffline(false);
      }
    });
  });
}
