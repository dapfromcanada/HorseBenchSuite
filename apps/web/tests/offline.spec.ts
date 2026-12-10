import { expect, test, type BrowserContext, type Page } from "@playwright/test";
import { api, GRAND_RIVER_ID, PEOPLE, resetDatabase, testPassword, tokenFor } from "./local";

/**
 * The offline app (modules/jobs/SPEC.md Phase 2, "Tests": Offline). On a tablet, as Tom:
 *   online: sign in, take job 1354 out (jobs_check_out needs the server);
 *   before that, Priya puts SK-220 x 1 on the job (inventory_allocate), so the packet has it;
 *   network cut: add 3.5 h, mark SK-220 x 1 used (its row) and HYD-OIL-46 x 4 L (Add part), a
 *     note and a photo, finish; reload with no network: the app opens, signed in, and everything
 *     is still there; sign-out is refused while it isn't synced;
 *   network back: the first check-in reaches the server but its answer is lost on the way back,
 *     so the work must STILL be on the tablet; the next sync sends it again and gets the same
 *     answer; only then are the local copies gone. On the server: the job is done, 3.5 h, one
 *     photo (in storage too), the note, and the two parts used, each exactly once (slice (l):
 *     jobs SPEC Phase 3, Tests row "Offline with parts").
 *
 * Drives jobs' field screens (their test hooks, mailed 2026-12-07) and reads the tablet's own
 * IndexedDB ("hbs-offline") to see what the device holds. Changes the database: resets before
 * and after, so the screenshot tests never see it.
 */

const TOM = "tom.kowalczyk@grandriver.test";
const JOB = 1354;
const NOTE = "Replaced shaft seal, pressure tested OK";
// An 8x8 JPEG (the one jobs' tests and tools/seed_photo_files.py use).
const PHOTO = Buffer.from(
  "/9j/4AAQSkZJRgABAQEAYABgAAD/2wBDAAMCAgMCAgMDAwMEAwMEBQgFBQQEBQoHBwYIDAoMDAsKCwsNDhIQDQ4RDgsLEBYQERMUFRUVDA8XGBYUGBIUFRT/2wBDAQMEBAUEBQkFBQkUDQsNFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBT/wAARCAAIAAgDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDEooor9dPyQ//Z",
  "base64",
);

test.beforeAll(() => resetDatabase());
test.afterAll(() => resetDatabase());

type Held = {
  checkoutId: string;
  state: string;
  finished: unknown;
  timeEntries: unknown[];
  partsUsed?: { id: string; item_id: string; qty: number }[];
  notes: unknown[];
  photos: unknown[];
};

/** What the tablet holds in IndexedDB right now: its jobs and how many photo files. */
async function onDevice(page: Page): Promise<{ jobs: Held[]; photoFiles: number; answers: number }> {
  return page.evaluate(
    () =>
      new Promise((resolve, reject) => {
        const req = indexedDB.open("hbs-offline");
        req.onerror = () => reject(req.error);
        req.onsuccess = () => {
          const db = req.result;
          const tx = db.transaction(["jobs", "photos", "answers"], "readonly");
          const jobs = tx.objectStore("jobs").getAll();
          const photos = tx.objectStore("photos").count();
          const answers = tx.objectStore("answers").count();
          tx.oncomplete = () => {
            db.close();
            resolve({ jobs: jobs.result as Held[], photoFiles: photos.result, answers: answers.result });
          };
        };
      }),
  );
}

/** Wait until the service worker controls the page and has kept the app's start page. */
async function appKeptForOffline(page: Page): Promise<void> {
  await expect
    .poll(
      () =>
        page.evaluate(async () => {
          if (!navigator.serviceWorker.controller) return false;
          return Boolean(await caches.match("/", { ignoreVary: true }));
        }),
      { timeout: 30_000 },
    )
    .toBe(true);
}

async function serverRows(path: string): Promise<Record<string, unknown>[]> {
  const r = await api(`/rest/v1/${path}`, { key: "service" });
  expect(r.status, JSON.stringify(r.body)).toBe(200);
  return r.body as Record<string, unknown>[];
}

const tab = (page: Page, name: string) => page.getByRole("tab", { name, exact: true });

/** A Grand River part's id by its number (seed). */
async function partId(number: string): Promise<string> {
  const rows = await serverRows(
    `inventory_items?select=id&client_id=eq.${GRAND_RIVER_ID}&part_number=eq.${encodeURIComponent(number)}`,
  );
  expect(rows).toHaveLength(1);
  return String(rows[0]?.id);
}

/** jobs' tablet Parts tab: one part's row (hooks mailed 2026-12-09). */
const partRow = (page: Page, part: string) => page.locator(`[data-testid="tablet-part-row"][data-part="${part}"]`);

test("offline: take out, work with no signal, reload, sign-out refused, sync exactly once", async ({ browser }) => {
  const ctx: BrowserContext = await browser.newContext({ viewport: { width: 820, height: 1180 }, hasTouch: true, isMobile: true });
  const page = await ctx.newPage();

  // The office puts SK-220 x 1 on the job first (as Priya), so the tablet has it on the job.
  const [jobBefore] = await serverRows(`jobs?select=id&number=eq.${JOB}&client_id=eq.${GRAND_RIVER_ID}`);
  const sk220 = await partId("SK-220");
  const oil = await partId("HYD-OIL-46");
  const priya = await tokenFor(PEOPLE.priya.email, testPassword());
  const allocated = await api("/rest/v1/rpc/inventory_allocate", {
    method: "POST",
    bearer: priya,
    body: { job_id: jobBefore?.id, item_id: sk220, qty: 1, location_id: null },
  });
  expect(allocated.status, JSON.stringify(allocated.body)).toBeLessThan(300);

  // Online: sign in (saves the person for offline), take the job out.
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(TOM);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: "Sign in" }).click();
  await page.getByTestId("screen-home").waitFor();
  await page.goto("/m/jobs/tablet");
  await page.getByTestId("screen-my-jobs").waitFor();
  await page.getByTestId("scheduled-job-card").filter({ hasText: `Job ${JOB}` }).getByRole("button", { name: "Take out" }).click();
  await page.getByTestId("screen-tablet-job").waitFor();
  const jobUrl = page.url();
  const [jobRow] = await serverRows(`jobs?select=id,status&number=eq.${JOB}&client_id=eq.d1000000-0000-4000-8000-000000000000`);
  expect(jobRow?.status).toBe("checked_out");
  await appKeptForOffline(page);
  // Reload once online so every file the job page uses is kept too.
  await page.reload();
  await page.getByTestId("screen-tablet-job").waitFor();
  await appKeptForOffline(page);

  // Network cut: the work.
  await ctx.setOffline(true);
  await expect(page.getByTestId("offline-banner")).toHaveText("Offline · 1 job not synced");
  await tab(page, "Time").click();
  await page.getByLabel("Hours").fill("3");
  await page.getByLabel("Minutes").fill("30");
  await page.getByRole("button", { name: "Add time" }).click();
  await expect(page.getByTestId("tablet-time-total")).toHaveText("Total: 3 h 30 min");
  // Parts: SK-220 from its row (it's on the job), HYD-OIL-46 x 4 L through Add part.
  await tab(page, "Parts").click();
  await partRow(page, "SK-220").getByLabel("Used", { exact: true }).fill("1");
  await partRow(page, "SK-220").getByRole("button", { name: "Save" }).click();
  await expect(partRow(page, "SK-220").getByTestId("tablet-part-used")).toHaveText("Used: 1");
  const add = page.getByTestId("tablet-part-add");
  await add.getByLabel("Part").selectOption(oil);
  await add.getByLabel("Used", { exact: true }).fill("4");
  await add.getByRole("button", { name: "Add part" }).click();
  await expect(partRow(page, "HYD-OIL-46").getByTestId("tablet-part-used")).toHaveText("Used: 4 L");
  await tab(page, "Notes").click();
  await page.getByLabel("Note", { exact: true }).fill(NOTE);
  await page.getByRole("button", { name: "Add note" }).click();
  await expect(page.getByTestId("tablet-note")).toHaveCount(1);
  await tab(page, "Photos").click();
  await page.getByTestId("take-photo").setInputFiles({ name: "seal.jpg", mimeType: "image/jpeg", buffer: PHOTO });
  await expect(page.getByTestId("tablet-photo")).toHaveCount(1);
  await page.getByRole("button", { name: "Finish job" }).click();
  await page.getByRole("dialog").getByRole("button", { name: "Finish job" }).click();
  await expect(page.getByTestId("tablet-finished")).toContainText("Finished on ");

  // Reload with no network: the app opens, signed in, and the work is still there.
  await page.reload();
  await page.getByTestId("screen-tablet-job").waitFor();
  await expect(page.getByTestId("offline-banner")).toHaveText("Offline · 1 job not synced");
  await expect(page.getByTestId("tablet-finished")).toContainText("Finished on ");
  await tab(page, "Time").click();
  await expect(page.getByTestId("tablet-time-total")).toHaveText("Total: 3 h 30 min");
  // Finished: the rows are read-only, each saying what was used (jobs' hooks: no fields, no buttons).
  await tab(page, "Parts").click();
  await expect(partRow(page, "SK-220")).toContainText("Used: 1");
  await expect(partRow(page, "HYD-OIL-46")).toContainText("Used: 4 L");
  await expect(page.getByTestId("tablet-parts").getByRole("button")).toHaveCount(0);
  await tab(page, "Notes").click();
  await expect(page.getByTestId("tablet-note")).toHaveText(NOTE);
  await tab(page, "Photos").click();
  await expect(page.getByTestId("tablet-photo")).toHaveCount(1);
  let held = await onDevice(page);
  const partLines = held.jobs[0]?.partsUsed ?? [];
  expect(held.jobs).toHaveLength(1);
  expect(held.jobs[0]?.state).toBe("waiting");
  expect(partLines.map((l) => [l.item_id, l.qty])).toEqual([
    [sk220, 1],
    [oil, 4],
  ]);
  expect(held.photoFiles).toBe(1);
  // Nothing reached the server.
  expect(await serverRows(`job_checkins?select=id&checkout_id=eq.${held.jobs[0]?.checkoutId}`)).toHaveLength(0);

  // Sign-out is refused while the job isn't synced.
  await page.goto("/");
  await page.getByTestId("screen-home").waitFor();
  await page.getByRole("button", { name: "Sign out" }).click();
  await expect(page.getByTestId("error-message")).toHaveText("1 job isn't synced yet. Connect to the internet first.");
  await expect(page.getByTestId("screen-home")).toBeVisible();

  // Network back, but the first check-in's answer is lost on the way back: the server has it,
  // the tablet doesn't know, so the tablet must keep everything.
  let checkIns = 0;
  await page.route("**/rest/v1/rpc/jobs_check_in", async (route) => {
    checkIns += 1;
    if (checkIns === 1) {
      await route.fetch(); // reaches the server and is applied there
      await route.abort("internetdisconnected"); // the answer never arrives
      return;
    }
    await route.continue();
  });
  await page.goto(jobUrl);
  await page.getByTestId("screen-tablet-job").waitFor();
  await ctx.setOffline(false);
  await page.evaluate(() => window.dispatchEvent(new Event("online")));
  await expect.poll(() => checkIns, { timeout: 30_000 }).toBeGreaterThanOrEqual(1);
  const checkoutId = held.jobs[0]?.checkoutId;
  await expect.poll(async () => (await serverRows(`job_checkins?select=id&checkout_id=eq.${checkoutId}`)).length).toBe(1);
  held = await onDevice(page);
  expect(held.jobs.map((j) => j.checkoutId), "kept on the tablet until the answer arrives").toEqual([checkoutId]);
  expect(held.photoFiles).toBe(1);

  // The next sync sends the same check-in again: the same answer, and now the copies go.
  await page.getByTestId("offline-banner").getByRole("button", { name: "Sync now" }).click();
  await expect(page.getByTestId("offline-banner")).toHaveText("Online · All synced", { timeout: 30_000 });
  expect(checkIns).toBe(2);
  held = await onDevice(page);
  expect(held.jobs).toHaveLength(0);
  expect(held.photoFiles).toBe(0);
  expect(held.answers).toBe(1);

  // On the server, exactly once.
  const jobId = String(jobRow?.id);
  const [done] = await serverRows(`jobs?select=status,labour_minutes&id=eq.${jobId}`);
  expect(done).toEqual({ status: "done", labour_minutes: 210 });
  expect(await serverRows(`job_checkins?select=outcome&checkout_id=eq.${checkoutId}`)).toEqual([{ outcome: "applied" }]);
  expect(await serverRows(`job_time_entries?select=minutes&job_id=eq.${jobId}`)).toEqual([{ minutes: 210 }]);
  expect(await serverRows(`job_notes?select=body&job_id=eq.${jobId}`)).toEqual([{ body: NOTE }]);
  const photos = await serverRows(`job_photos?select=storage_path&job_id=eq.${jobId}`);
  expect(photos).toHaveLength(1);
  // ...and its file is in storage, where jobs_check_in looked for it.
  const file = await api(`/storage/v1/object/info/job-photos/${String(photos[0]?.storage_path)}`, { key: "service" });
  expect(file.status, JSON.stringify(file.body)).toBe(200);
  // ...and the parts: each used once, under the tablet's own line ids; nothing went back (all of
  // SK-220's allocation was used; the oil was allocated at check-in and used).
  const moves = await serverRows(`inventory_moves?select=id,kind,item_id,qty&job_id=eq.${jobId}`);
  const uses = moves.filter((m) => m.kind === "use");
  expect(uses.map((m) => `${String(m.item_id)} ${Number(m.qty)}`).sort()).toEqual([`${sk220} 1`, `${oil} 4`].sort());
  expect(uses.map((m) => String(m.id)).sort()).toEqual(partLines.map((l) => l.id).sort());
  expect(moves.filter((m) => m.kind === "return")).toEqual([]);

  // Synced: sign-out works now.
  await page.goto("/");
  await page.getByRole("button", { name: "Sign out" }).click();
  await page.getByLabel("Email").waitFor();
  await ctx.close();
});
