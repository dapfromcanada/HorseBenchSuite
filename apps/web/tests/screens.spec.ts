/**
 * Screenshot tests (GUI_Standards.md §12): Sign in, Forgot password, Set password, Home, Setup and
 * Business details (both as Dana, the admin); people's People, Person (Tom), Add certification and
 * Training matrix, and customers' Customers, Customer (Paris Plains Dairy), Add customer and
 * Import customers with a bad row, and jobs' Jobs (the first screen: a year of jobs), Job (1341,
 * open), Add job, Job types and Add job type (as Priya, office), scheduling's Schedule (Priya),
 * My schedule (Aaron, a tech), Schedule a job refused (Jordan for 1341) and jobs' Mark done (1355), in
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
    const date = /\b(?:(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun), )?[A-Z][a-z]{2} \d{1,2}, \d{4}\b/g;
    const walk = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    for (let n = walk.nextNode(); n; n = walk.nextNode()) {
      if (n.nodeValue && date.test(n.nodeValue)) n.nodeValue = n.nodeValue.replace(date, "[date]");
      date.lastIndex = 0;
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
      await expect(page).toHaveScreenshot(`job-${scheme}.png`, { fullPage: true, mask: dates(page) });
    });

    test(`add job (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/jobs/new");
      await settle(page, "screen-job-form");
      await expect(page.getByRole("button", { name: "Save job" })).toBeVisible();
      await expect(page).toHaveScreenshot(`job-form-${scheme}.png`, { fullPage: true, mask: dates(page) });
    });

    test(`job types (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/jobs/types");
      await settle(page, "screen-job-types");
      const touch = test.info().project.name !== "screens-desktop";
      await expect(page.getByTestId(touch ? "job-type-card" : "job-type-row")).toHaveCount(9);
      await expect(page).toHaveScreenshot(`job-types-${scheme}.png`, { fullPage: true });
    });

    test(`add job type (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/jobs/types/new");
      await settle(page, "screen-job-type-form");
      await expect(page.getByTestId("type-certifications")).toBeVisible();
      await expect(page).toHaveScreenshot(`job-type-form-${scheme}.png`, { fullPage: true });
    });

    test(`schedule (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto("/m/scheduling");
      await settle(page, "screen-schedule");
      // The week from today: the seed's jobs 1355 (today+2), 1359 (today+3), 1354 (today+6).
      await expect(page.getByTestId(touch() ? "schedule-card" : "schedule-row")).toHaveCount(3);
      await expect(page).toHaveScreenshot(`schedule-${scheme}.png`, { fullPage: true, mask: await daysAndDateFields(page) });
    });

    test(`my schedule, a tech (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.aaron.email);
      await page.goto("/m/scheduling");
      await settle(page, "screen-schedule");
      // Aaron's own week: 1355 (today+2) and 1359 (today+3), read-only.
      await expect(page.getByTestId(touch() ? "schedule-card" : "schedule-row")).toHaveCount(2);
      await expect(page.getByRole("link", { name: /schedule a job|move/i })).toHaveCount(0);
      await expect(page).toHaveScreenshot(`my-schedule-${scheme}.png`, { fullPage: true, mask: await daysAndDateFields(page) });
    });

    test(`schedule a job, refused (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto(`/m/scheduling/job/${await jobId(1341)}`);
      await settle(page, "screen-schedule-form");
      // Job 1341 needs Manual machining; Jordan Price has no certifications: refused, word for word.
      await page.locator("#schedule-day").fill(shopDay(2));
      await page.locator("#schedule-everyone").check();
      await page.locator("#schedule-person").selectOption(JORDAN_ID);
      await page.getByRole("button", { name: "Save schedule" }).click();
      await expect(page.getByTestId("error-message")).toContainText("Jordan Price can't do this job on");
      await expect(page.getByTestId("error-message")).toContainText("missing Manual machining");
      await expect(page).toHaveScreenshot(`schedule-form-refused-${scheme}.png`, { fullPage: true, mask: await daysAndDateFields(page) });
    });

    test(`mark done (${scheme})`, async ({ page }) => {
      await signInAs(page, PEOPLE.priya.email);
      await page.goto(`/m/jobs/job/${await jobId(1355)}/done`);
      await settle(page, "screen-mark-done");
      await expect(page.getByTestId("mark-done-assigned")).toContainText("Aaron Little");
      await expect(page).toHaveScreenshot(`mark-done-${scheme}.png`, { fullPage: true, mask: await daysAndDateFields(page) });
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
