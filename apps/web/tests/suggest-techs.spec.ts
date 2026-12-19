import { expect, test, type Browser, type Locator, type Page } from "@playwright/test";
import { api, GRAND_RIVER_ID, PEOPLE, resetDatabase, testPassword, tokenFor } from "./local";

/**
 * T3 (Phase 4 test gaps, 2026-12-18; split agreed with ai by mail): ai's Suggest techs panel on the
 * Schedule page, through the screens, with ai's fake service (no AI key, no network).
 * 1. Tom (a tech): no Suggest techs, on My schedule or by address.
 * 2. Priya (office): a press shows ai's count line and one row per pick.
 * 3. Approve one: its badge says Approved and the job really is scheduled.
 * 4. Out of date: the office schedules a suggested job by hand; Approve on that row then says so.
 * 5. Approve all: "Schedule all N?", then "N scheduled.", and nothing is left Suggested.
 * Rows and people are counted, never named, so a change in the fake's picks doesn't break it.
 * One press as Priya (ai's limit is 10 a minute a person). Changes the database: resets before and
 * after (each press adds an agent_log row nobody can delete).
 */

const ROW = '[data-testid^="ai-suggestion-"]';
const STALE = "This suggestion is out of date. Press Suggest techs again.";

test.beforeAll(() => resetDatabase());
test.afterAll(() => resetDatabase());

async function service<T>(path: string): Promise<T> {
  const r = await api(path, { key: "service" });
  expect(r.status, `${path}: ${JSON.stringify(r.body)}`).toBe(200);
  return r.body as T;
}

async function signedIn(browser: Browser, email: string): Promise<Page> {
  const ctx = await browser.newContext({ viewport: { width: 1280, height: 800 } });
  const page = await ctx.newPage();
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.getByTestId("screen-home").waitFor();
  return page;
}

/** The suggestion's id from its row's test id. */
async function rowId(row: Locator): Promise<string> {
  return ((await row.getAttribute("data-testid")) ?? "").replace("ai-suggestion-", "");
}

type Pick = { job_id: string; person_name: string; work_on: string; start_time: string | null };

/** A suggestion's job, person, day and start, read as Priya (ai's view answers for its own shop). */
async function pickOf(id: string): Promise<Pick> {
  const token = await tokenFor(PEOPLE.priya.email, testPassword());
  const r = await api(`/rest/v1/ai_suggestion_v1?select=job_id,person_name,work_on,start_time&id=eq.${id}`, { bearer: token });
  expect(r.status, JSON.stringify(r.body)).toBe(200);
  const [s] = r.body as Pick[];
  expect(s, `suggestion ${id}`).toBeTruthy();
  return s;
}

test("T3: a tech has no Suggest techs", async ({ browser }) => {
  const page = await signedIn(browser, "tom.kowalczyk@grandriver.test");
  await page.goto("/m/scheduling");
  await page.getByTestId("screen-schedule").waitFor();
  await expect(page.getByTestId("ai-suggest-button")).toHaveCount(0);
  await expect(page.getByTestId("ai-suggest")).toHaveCount(0);
  await page.context().close();
});

test("T3: Suggest techs: press, approve one, an out-of-date pick, Approve all", async ({ browser }) => {
  test.setTimeout(120_000);
  const page = await signedIn(browser, PEOPLE.priya.email);
  await page.goto("/m/scheduling");
  await page.getByTestId("screen-schedule").waitFor();
  const panel = page.getByTestId("ai-suggest");

  // 1. Press: ai's count line, and one row per pick.
  await page.getByTestId("ai-suggest-button").click();
  await expect(panel).toContainText(/\d+ suggestions? for \d+ open jobs?\./, { timeout: 30_000 });
  const rows = panel.locator(ROW);
  await expect(rows.first()).toBeVisible();
  const total = await rows.count();
  expect(total, "the fake suggests at least 3 picks on the seed").toBeGreaterThanOrEqual(3);
  for (let i = 0; i < total; i++) await expect(rows.nth(i)).toContainText("Suggested");

  // 2. Approve one: badge Approved, and the job is scheduled to that person on that day.
  const first = rows.nth(0);
  const firstId = await rowId(first);
  await first.getByRole("button", { name: "Approve", exact: true }).click();
  await expect(panel.locator(`[data-testid="ai-suggestion-${firstId}"]`)).toContainText("Approved");
  const picked = await pickOf(firstId);
  const placed = await service<{ work_on: string; users: { full_name: string } }[]>(
    `/rest/v1/assignments?select=work_on,users(full_name)&job_id=eq.${picked.job_id}`,
  );
  expect(placed.map((a) => [a.users.full_name, a.work_on])).toEqual([[picked.person_name, picked.work_on]]);
  const [job] = await service<{ status: string }[]>(`/rest/v1/jobs?select=status&id=eq.${picked.job_id}`);
  expect(job.status).toBe("scheduled");

  // 3. Out of date: the office schedules another pick's job by hand first, in exactly the slot
  // suggested (same person, day and start), so no other pick is put out of date by it.
  const secondId = await rowId(panel.locator(ROW).filter({ hasText: "Suggested" }).first());
  expect(secondId).not.toBe(firstId);
  const second = panel.locator(`[data-testid="ai-suggestion-${secondId}"]`);
  const other = await pickOf(secondId);
  const [person] = await service<{ id: string }[]>(
    `/rest/v1/users?select=id&client_id=eq.${GRAND_RIVER_ID}&full_name=eq.${encodeURIComponent(other.person_name)}`,
  );
  const priya = await tokenFor(PEOPLE.priya.email, testPassword());
  const r = await api("/rest/v1/rpc/scheduling_assign", {
    method: "POST",
    bearer: priya,
    body: { job_id: other.job_id, user_id: person.id, work_on: other.work_on, start_time: other.start_time, expected_minutes: null },
  });
  expect(r.status, JSON.stringify(r.body)).toBeLessThan(300);
  await second.getByRole("button", { name: "Approve", exact: true }).click();
  await expect(second).toContainText(STALE);
  await expect(second).toContainText("Out of date");

  // 4. Approve all: asks first with the count still Suggested, then says how many were scheduled.
  const left = total - 2;
  await page.getByTestId("ai-approve-all").click();
  const dialog = page.getByRole("dialog");
  await expect(dialog).toContainText(`Schedule all ${left}?`);
  await dialog.getByRole("button", { name: "Schedule all", exact: true }).click();
  await expect(panel).toContainText(`${left} scheduled.`);
  for (let i = 0; i < total; i++) await expect(rows.nth(i)).not.toContainText("Suggested");
  await expect(page.getByTestId("ai-approve-all")).toHaveCount(0);
  await page.context().close();
});
