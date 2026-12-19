import { expect, test, type Page } from "@playwright/test";
import { api, GRAND_RIVER_ID, PEOPLE, resetDatabase, testPassword, tokenFor } from "./local";

/**
 * X4 (explore pass 2, 2026-12-18, bug 1): Aaron takes a job out on a tablet, goes offline and adds a
 * note; the office recalls the job. Back online the tablet said "Recalled by the office", had no way
 * to send the note, kept "1 job not synced" and refused Sign out forever.
 *
 * Work from the tablet is never thrown away (jobs SPEC): work that arrives after a recall is saved
 * as needs review and the job is not changed. So once the recall is known, the tablet sends the typed
 * work by itself; the office gets it as needs review, the job stays scheduled, and Aaron can sign out.
 * Changes the database: resets before and after.
 */

const NOTE = "Recall test: the drive belt is worn.";

test.beforeAll(() => resetDatabase());
test.afterAll(() => resetDatabase());

async function service<T>(path: string): Promise<T> {
  const r = await api(path, { key: "service" });
  expect(r.status, JSON.stringify(r.body)).toBe(200);
  return r.body as T;
}

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));
}

test("X4: work typed on a job recalled while offline reaches the office, and the tech can sign out", async ({ browser }) => {
  test.setTimeout(180_000);
  const ctx = await browser.newContext({ viewport: { width: 820, height: 1180 }, hasTouch: true, isMobile: true });
  const page = await ctx.newPage();
  await signIn(page, PEOPLE.aaron.email);
  await page.goto("/m/jobs/tablet");
  await expect(page.getByTestId("offline-banner")).toHaveText("Online · All synced");
  const card = page.getByTestId("scheduled-job-card").first();
  const number = Number(/Job (\d+)/.exec(await card.innerText())?.[1]);
  expect(number).toBeGreaterThan(0);
  await card.getByRole("button", { name: "Take out" }).click();
  await page.getByTestId("screen-tablet-job").waitFor();
  const [job] = await service<{ id: string }[]>(`/rest/v1/jobs?select=id&client_id=eq.${GRAND_RIVER_ID}&number=eq.${number}`);

  // Offline: a note.
  await ctx.setOffline(true);
  await page.getByRole("tab", { name: "Notes", exact: true }).click();
  await page.getByLabel("Note", { exact: true }).fill(NOTE);
  await page.getByRole("button", { name: "Add note" }).click();
  await expect(page.getByTestId("tablet-note")).toHaveCount(1);

  // Meanwhile the office recalls it.
  const priya = await tokenFor(PEOPLE.priya.email, testPassword());
  const r = await api("/rest/v1/rpc/scheduling_recall", { method: "POST", bearer: priya, body: { job_id: job.id, reason: "The customer moved the visit." } });
  expect(r.status, JSON.stringify(r.body)).toBeLessThan(300);

  // Back online: the note reaches the office, saved as needs review; the job is not changed.
  await ctx.setOffline(false);
  await page.evaluate(() => window.dispatchEvent(new Event("online")));
  await expect
    .poll(async () => (await service<unknown[]>(`/rest/v1/job_notes?select=id&job_id=eq.${job.id}&body=eq.${encodeURIComponent(NOTE)}`)).length, {
      timeout: 60_000,
    })
    .toBe(1);
  const outs = await service<{ state: string; job_checkins: { outcome: string }[] }[]>(
    `/rest/v1/job_checkouts?select=state,job_checkins(outcome)&job_id=eq.${job.id}`,
  );
  expect(outs.map((o) => [o.state, o.job_checkins.map((c) => c.outcome)])).toEqual([["recalled", ["needs_review"]]]);
  const [after] = await service<{ status: string }[]>(`/rest/v1/jobs?select=status&id=eq.${job.id}`);
  expect(after.status).toBe("scheduled");

  // Nothing is held on the tablet now: All synced, and Sign out works.
  await expect(page.getByTestId("offline-banner")).toHaveText("Online · All synced", { timeout: 20_000 });
  await page.goto("/");
  await page.getByTestId("screen-home").waitFor();
  await page.getByRole("button", { name: "Sign out" }).click();
  await expect(page.getByTestId("screen-sign-in")).toBeVisible();
  await ctx.close();
});
