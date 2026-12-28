import { expect, test, type Page } from "@playwright/test";
// Placed here by shell from modules/scheduling/tests/e2e (scheduling 4d1bbc5, explore #3); the import is "./local" here.
import { api, PEOPLE, resetDatabase, testPassword, tokenFor } from "./local";

/**
 * Explore #3 (Derek, 2026-12-28): an office person with "Assign people" off keeps the whole shop
 * schedule, read only; it turned into "My schedule" / "Nothing on your schedule this week." Dana
 * switches it off for Priya through foundation's own function. Techs keep "My schedule". Written by
 * scheduling for shell's apps/web/tests (the "field" project): it changes the database, so it resets
 * before and after.
 */

const PRIYA_ID = "d1000000-0000-4000-8000-000000000002";
const TOM_ID = "d1000000-0000-4000-8000-000000000005";
const TOM = "tom.kowalczyk@grandriver.test";
const REFUSED = "You can't change the schedule. Ask an admin to turn it on for you.";

test.beforeAll(() => resetDatabase());
test.afterAll(() => resetDatabase());

/** The reset restarts the API: retry once on a dropped connection only. */
async function token(email: string): Promise<string> {
  try {
    return await tokenFor(email, testPassword());
  } catch (e) {
    if (!(e instanceof TypeError && e.message === "fetch failed")) throw e;
    return tokenFor(email, testPassword());
  }
}

async function assignPeople(isOn: boolean) {
  const r = await api("/rest/v1/rpc/foundation_set_person_permission", {
    method: "POST",
    bearer: await token(PEOPLE.dana.email),
    body: { user_id: PRIYA_ID, permission: "schedule", is_on: isOn },
  });
  expect(r.status, JSON.stringify(r.body)).toBeLessThan(300);
}

async function openSchedule(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page.getByTestId("screen-home")).toBeVisible();
  await page.goto("/m/scheduling");
}

/** Every line of the week on show: its cells' words. */
async function lines(page: Page): Promise<string[][]> {
  await expect(page.getByTestId("schedule-row").first()).toBeVisible({ timeout: 15_000 });
  return page
    .getByTestId("schedule-row")
    .evaluateAll((rows) => rows.map((r) => [...r.querySelectorAll("td")].map((c) => (c as HTMLElement).innerText.trim())));
}
/** Day, time, who, job and work order, customer, site: without the notes under the person's name. */
const work = (rows: string[][]) => rows.map((c) => [c[0], c[1], (c[2] ?? "").split("\n")[0], c[3], c[4], c[5]]);

const heading = (page: Page, name: string) => page.getByRole("heading", { name, exact: true });
const suggest = (page: Page) => page.getByRole("button", { name: "Suggest techs" });

test("Assign people off: Priya still sees the whole shop's week, with nothing to change it", async ({ browser }) => {
  test.setTimeout(180_000);
  const see = async (email: string, look: (page: Page) => Promise<void>) => {
    const context = await browser.newContext();
    const page = await context.newPage();
    await openSchedule(page, email);
    await look(page);
    await context.close();
  };

  let danas: string[][] = [];
  let on: string[][] = [];
  await see(PEOPLE.dana.email, async (page) => {
    danas = await lines(page);
  });
  await see(PEOPLE.priya.email, async (page) => {
    on = await lines(page);
    await expect(suggest(page)).toBeVisible(); // on: she may ask for suggestions
  });
  expect(new Set(work(danas).map((c) => c[2])).size, "more than one person's work").toBeGreaterThan(1);

  await assignPeople(false);
  await see(PEOPLE.priya.email, async (page) => {
    await expect(suggest(page)).toHaveCount(0);
    const off = await lines(page);
    await expect(heading(page, "Schedule")).toBeVisible();
    await expect(heading(page, "My schedule")).toHaveCount(0);
    expect(work(off)).toEqual(work(danas));
    expect(off).toEqual(on); // warnings and badges too
    await expect(page.getByLabel("Person", { exact: true })).toBeVisible();
    await expect(
      page.getByTestId("screen-schedule").getByRole("button", { name: /assign|move|remove|take off|recall|suggest/i }),
    ).toHaveCount(0);

    // An empty week doesn't send her to a Schedule button she hasn't got.
    await page.getByLabel("Week from").fill("2031-01-06");
    await expect(page.getByTestId("schedule-empty")).toHaveText("Nothing scheduled this week.");
  });

  // Whatever the screen shows, the database refuses her.
  const jobs = await api("/rest/v1/scheduling_assignment_v2?select=job_id,work_on&job_status=eq.scheduled&limit=1", {
    bearer: await token(PEOPLE.priya.email),
  });
  const job = (jobs.body as { job_id: string; work_on: string }[])[0];
  expect(job).toBeTruthy();
  const r = await api("/rest/v1/rpc/scheduling_assign", {
    method: "POST",
    bearer: await token(PEOPLE.priya.email),
    body: { job_id: job?.job_id, user_id: TOM_ID, work_on: job?.work_on, start_time: null, expected_minutes: null },
  });
  expect(r.status).toBe(403);
  expect(JSON.stringify(r.body)).toContain(REFUSED);

  // Back on: Suggest techs is back.
  await assignPeople(true);
  await see(PEOPLE.priya.email, async (page) => {
    await expect(suggest(page)).toBeVisible({ timeout: 15_000 });
  });
});

test("a tech keeps My schedule", async ({ page }) => {
  await openSchedule(page, TOM);
  await expect(heading(page, "My schedule")).toBeVisible();
  await expect(suggest(page)).toHaveCount(0);
  await expect(page.getByLabel("Person", { exact: true })).toHaveCount(0);
});
