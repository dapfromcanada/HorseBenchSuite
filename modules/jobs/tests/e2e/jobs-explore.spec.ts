import { expect, test, type Browser, type Page } from "@playwright/test";
// In apps/web/tests this is "./local".
import { resetDatabase, testPassword } from "../../../../apps/web/tests/local";

/**
 * jobs' fixes from the exploratory pass of 2026-12-12 (oversight/AUDIT_LOG.md), written by jobs for
 * shell's apps/web/tests:
 *   E3   the tablet refuses more than 24 hours a day for the person;
 *   E11  a long note wraps on the tablet (no sideways scrolling);
 *   E14  after check-in the tablet's job page says it was checked in;
 *   E17  the Jobs list shows 50 a page.
 * Seed facts used: Tom Kowalczyk has job 1354 scheduled (certified); Grand River has more than 50
 * jobs. The steps change the database (1354 taken out and checked in): the file resets before and
 * after itself (shell's "field" project, like jobs-field.spec.ts).
 */

test.beforeAll(() => resetDatabase());
test.afterAll(() => resetDatabase());

const TOM = "tom.kowalczyk@grandriver.test";
const PRIYA = "priya.raman@grandriver.test";
const MY_JOBS_NOTE = "Jobs already on this tablet are in My jobs.";
const OVER = /^Tom Kowalczyk would have more than 24 hours on [A-Z][a-z]{2} \d{1,2}, \d{4}\.$/;

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));
}

// For the reply to the overseer: HBS_SHOTS=<folder> saves a picture of each new message.
async function shot(page: Page, name: string) {
  if (process.env.HBS_SHOTS) await page.screenshot({ path: `${process.env.HBS_SHOTS}/${name}.png`, fullPage: true });
}

const tab = (page: Page, name: string) => page.getByRole("tab", { name, exact: true });

async function tablet(browser: Browser) {
  const ctx = await browser.newContext({ viewport: { width: 820, height: 1180 }, hasTouch: true, isMobile: true });
  return { ctx, page: await ctx.newPage() };
}

test.describe.serial("jobs: exploratory pass fixes", () => {
  test("E3, E11, E14: tablet: no more than 24 h a day; a long note wraps; checked in afterwards", async ({ browser }) => {
    const { ctx, page } = await tablet(browser);
    await signIn(page, TOM);
    await page.goto("/m/jobs/tablet");
    const card = page.getByTestId("scheduled-job-card").filter({ hasText: "Job 1354" });
    await card.getByRole("button", { name: "Take out" }).click();
    await page.getByTestId("screen-tablet-job").waitFor();
    const jobUrl = page.url();

    // E3: 99 h is refused, nothing added; 24 h is fine; one more minute is refused.
    await tab(page, "Time").click();
    await page.getByLabel("Hours").fill("99");
    await page.getByLabel("Minutes").fill("0");
    await page.getByRole("button", { name: "Add time" }).click();
    await expect(page.locator("#time-minutes-note")).toHaveText(OVER);
    await expect(page.getByTestId("tablet-time")).toHaveCount(0);
    await page.getByLabel("Hours").fill("24");
    await page.getByRole("button", { name: "Add time" }).click();
    await expect(page.getByTestId("tablet-time-total")).toHaveText("Total: 24 h");
    await page.getByLabel("Hours").fill("0");
    await page.getByLabel("Minutes").fill("1");
    await page.getByRole("button", { name: "Add time" }).click();
    await expect(page.locator("#time-minutes-note")).toHaveText(OVER);
    await expect(page.getByTestId("tablet-time")).toHaveCount(1);
    await shot(page, "jobs-explore-tablet-24h");

    // E11: a 3,000-character note with no spaces wraps inside the page: no sideways scrolling.
    await tab(page, "Notes").click();
    await page.getByLabel("Note", { exact: true }).fill("x".repeat(3000));
    await page.getByRole("button", { name: "Add note" }).click();
    await expect(page.getByTestId("tablet-note")).toHaveCount(1);
    const wide = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
    expect(wide).toBeLessThanOrEqual(0);
    const note = await page.getByTestId("tablet-note").boundingBox();
    expect((note?.x ?? 0) + (note?.width ?? 0)).toBeLessThanOrEqual(820);

    // E14: finish online; once synced, the job's page says it was checked in.
    await page.getByRole("button", { name: "Finish job" }).click();
    await page.getByRole("dialog").getByRole("button", { name: "Finish job" }).click();
    await expect(page.getByTestId("offline-banner")).toHaveText("Online · All synced", { timeout: 20_000 });
    await page.goto(jobUrl);
    await expect(page.getByRole("status").filter({ hasText: /^Job 1354/ })).toHaveText("Job 1354 was checked in.");
    await expect(page.getByRole("heading", { name: "Job 1354" })).toBeVisible();
    await shot(page, "jobs-explore-checked-in");
    await ctx.close();
  });

  test("E5: the Jobs list can't reach the server: its error page leads to My jobs", async ({ browser }) => {
    const { ctx, page } = await tablet(browser);
    await signIn(page, TOM);
    // The device is online, but the list's request never reaches the server.
    await page.route("**/rest/v1/jobs?*", (r) => r.abort("internetdisconnected"));
    await page.goto("/m/jobs");
    // The data client tries again a few times before it gives up.
    await expect(page.getByRole("alert")).toBeVisible({ timeout: 30_000 });
    await expect(page.getByTestId("jobs-offline-note")).toHaveText(MY_JOBS_NOTE);
    await expect(page.getByRole("button", { name: "Try again" })).toBeVisible();
    await shot(page, "jobs-explore-my-jobs-link");
    await page.getByTestId("go-my-jobs").click();
    await expect(page).toHaveURL(/\/m\/jobs\/tablet$/);
    await expect(page.getByTestId("screen-my-jobs")).toBeVisible();
    await ctx.close();
  });

  test("X8: job 1352's seeded photo loads on the Field work tab", async ({ browser }) => {
    // The seed adds the photo row; tools/seed_photo_files.py puts its file in storage (this file's
    // resetDatabase() runs it). Then the photo must show, never "We couldn't load this photo."
    const ctx = await browser.newContext({ viewport: { width: 1280, height: 800 } });
    const page = await ctx.newPage();
    await signIn(page, PRIYA);
    await page.goto("/m/jobs");
    await page.getByLabel("Search by job number, customer or machine").fill("1352");
    await page.getByRole("link", { name: "Job 1352" }).first().click();
    await page.getByRole("tab", { name: "Field work", exact: true }).click();
    const img = page.getByTestId("field-photo").locator("img").first();
    await expect(img).toBeVisible({ timeout: 15_000 });
    await expect.poll(() => img.evaluate((i: HTMLImageElement) => i.complete && i.naturalWidth > 0)).toBe(true);
    await expect(page.getByText("We couldn't load this photo.")).toHaveCount(0);
    await ctx.close();
  });

  test("E17: the Jobs list shows 50 a page, Previous and Next", async ({ browser }) => {
    const ctx = await browser.newContext({ viewport: { width: 1280, height: 800 } });
    const page = await ctx.newPage();
    // Finding 61: nothing on the Jobs list nests a block inside the intro's <p> (React warns
    // "<div> cannot be a descendant of <p>").
    const nesting: string[] = [];
    page.on("console", (m) => {
      if (/descendant of <p>|validateDOMNesting/.test(m.text())) nesting.push(m.text());
    });
    await signIn(page, PRIYA);
    await page.goto("/m/jobs");
    await page.getByTestId("job-row").first().waitFor();
    await expect(page.getByTestId("job-row")).toHaveCount(50);
    expect(await page.locator("p div, p input, p select").count(), "no block inside a <p>").toBe(0);
    expect(nesting).toEqual([]);
    const words = page.getByTestId("jobs-page");
    await expect(words).toHaveText(/^Jobs 1–50 of \d+$/);
    const total = Number((await words.textContent())?.match(/of (\d+)$/)?.[1]);
    expect(total).toBeGreaterThan(50);
    const previous = page.getByRole("button", { name: "Previous" });
    const next = page.getByRole("button", { name: "Next" });
    await expect(previous).toBeDisabled();
    const first = await page.getByTestId("job-row").first().textContent();
    await next.click();
    await expect(words).toHaveText(`Jobs 51–${Math.min(100, total)} of ${total}`);
    expect(await page.getByTestId("job-row").first().textContent()).not.toBe(first);
    await expect(previous).toBeEnabled();
    await shot(page, "jobs-explore-pager");

    // Scrolled, the column headings sit at the very top of the scrolling area: no row shows above
    // them (overseer 2026-12-12: "Job 1273" showed above and under the headings).
    await page.locator("main").evaluate((m) => m.scrollTo(0, 1500));
    const top = await page.locator("main").evaluate((m) => m.getBoundingClientRect().top);
    const heading = await page.getByRole("columnheader", { name: "Job", exact: true }).boundingBox();
    expect(Math.round(heading?.y ?? -1)).toBe(Math.round(top));
    const above = await page.evaluate((y) => {
      const el = document.elementFromPoint(400, y + 2);
      return el?.closest("[data-testid=job-row]") ? "a job row" : "nothing";
    }, top);
    expect(above).toBe("nothing");
    await page.locator("main").evaluate((m) => m.scrollTo(0, 0));
    // A search starts again at the first page; one match shows no pager.
    await page.getByLabel("Search by job number, customer or machine").fill("1354");
    await expect(page.getByTestId("job-row")).toHaveCount(1);
    await expect(page.getByTestId("jobs-pager")).toHaveCount(0);
    await page.getByLabel("Search by job number, customer or machine").fill("");
    await expect(words).toHaveText(`Jobs 1–50 of ${total}`);
    await ctx.close();
  });
});
