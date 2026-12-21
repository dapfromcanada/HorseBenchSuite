import { expect, test, type Page } from "@playwright/test";
import { api, resetDatabase, testPassword, tokenFor } from "./local";

/**
 * Slice 5.3 (Derek approved 2026-12-20): the tablet's offline store takes out a work order, not a
 * whole job. Priya adds work order 2 to one of Tom's scheduled jobs (Aaron supervising, Jordan on
 * the crew). On Aaron's tablet the store takes it out, keeps time per person, and sends it back in
 * one check-in: the office sees one time line per person on that work order. With "Time per person"
 * off the packet says so, and one line goes in for the supervisor. Drives the store itself (the
 * tablet screens are jobs'). Changes the database: resets before and after.
 */

const TOM = "d1000000-0000-4000-8000-000000000005";
const AARON = { email: "aaron.little@grandriver.test", id: "d1000000-0000-4000-8000-000000000006" };
const JORDAN = "d1000000-0000-4000-8000-000000000008";
const PRIYA = "priya.raman@grandriver.test";
const DANA = "dana.whitfield@grandriver.test";
const STORE = "/src/lib/offline/store.ts";

test.beforeAll(() => resetDatabase());
test.afterAll(() => resetDatabase());

async function token(email: string): Promise<string> {
  try {
    return await tokenFor(email, testPassword());
  } catch (e) {
    if (!(e instanceof TypeError && e.message === "fetch failed")) throw e;
    return tokenFor(email, testPassword());
  }
}

async function rpc(bearer: string, name: string, body: Record<string, unknown>) {
  const r = await api(`/rest/v1/rpc/${name}`, { method: "POST", bearer, body });
  expect(r.status, `${name}: ${JSON.stringify(r.body)}`).toBeLessThan(300);
  return r.body;
}

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));
}

/** A new work order on Tom's first scheduled job (each test adds its own), today, Aaron supervising and Jordan on the crew. */
async function workOrder(priya: string, title: string): Promise<{ wo: string; jobId: string }> {
  const today = new Date().toLocaleDateString("en-CA", { timeZone: "America/Toronto" });
  const rows = await api(`/rest/v1/scheduling_assignment_v1?user_id=eq.${TOM}&job_status=eq.scheduled&select=job_id,job_number&order=job_number`, { bearer: priya });
  const job = (rows.body as { job_id: string }[])[0];
  expect(job, JSON.stringify(rows.body)).toBeTruthy();
  const wo = (await rpc(priya, "jobs_save_work_order", {
    work_order_id: null, job_id: job.job_id, title, work_on: today, start_time: null,
    expected_minutes: null, notes: "Bring the skates.", kind_ids: [],
  })) as string;
  await rpc(priya, "scheduling_set_supervisor", { work_order_id: wo, user_id: AARON.id });
  await rpc(priya, "scheduling_add_crew", { work_order_id: wo, user_id: JORDAN });
  return { wo, jobId: job.job_id };
}

type Packet = {
  checkout_id: string;
  work_order_id?: string;
  work_order_number?: number;
  work_order_title?: string;
  crew?: { user_id: string; name: string; role: string }[];
  time_per_person?: boolean;
  warnings?: string[];
};

/**
 * On the page, through the app's own store: take the work order out, add each [minutes, person]
 * line, finish today and sync. Returns the packet and the store's answer.
 */
async function workOnTablet(page: Page, wo: string, lines: [number, string | null][]) {
  return page.evaluate(
    async ({ url, wo, lines }) => {
      const s = await import(/* @vite-ignore */ url);
      for (let i = 0; i < 100 && !(s.getSnapshot().ready && s.getSnapshot().online); i++) await new Promise((r) => setTimeout(r, 100));
      const job = await s.takeOutWorkOrder(wo);
      for (const [minutes, who] of lines) await s.addTime(job.checkoutId, minutes, null, who);
      const today = new Date().toLocaleDateString("en-CA", { timeZone: "America/Toronto" });
      await s.finish(job.checkoutId, today);
      await s.syncNow();
      const answer = s.getSnapshot().answers.find((a: { checkoutId: string }) => a.checkoutId === job.checkoutId);
      return { packet: job.packet as Packet, kept: s.getSnapshot().jobs.length, answer: answer ?? null };
    },
    { url: STORE, wo, lines },
  );
}

test("slice 5.3: the store takes out a work order and sends time per person", async ({ page, browser }) => {
  const priya = await token(PRIYA);
  const { wo } = await workOrder(priya, "Rig and move");

  await signIn(page, AARON.email);
  const { packet, kept, answer } = await workOnTablet(page, wo, [
    [90, AARON.id],
    [30, JORDAN],
  ]);
  expect(packet.work_order_id).toBe(wo);
  expect(packet.work_order_number).toBe(2);
  expect(packet.work_order_title).toBe("Rig and move");
  expect(packet.time_per_person).toBe(true);
  expect(packet.crew?.map((c) => c.user_id)).toEqual([JORDAN]);
  expect(answer?.outcome, JSON.stringify(answer)).toBe("applied");
  expect(kept).toBe(0);

  const time = await api(`/rest/v1/jobs_field_work_v1?kind=eq.time&work_order_id=eq.${wo}&select=user_id,minutes,entered_by&order=minutes`, { bearer: priya });
  expect(time.body).toEqual([
    { user_id: JORDAN, minutes: 30, entered_by: AARON.id },
    { user_id: AARON.id, minutes: 90, entered_by: AARON.id },
  ]);

  // Only the supervisor takes it out: Jordan's tablet gets jobs' refusal, word for word.
  const second = await workOrder(priya, "Set, level, anchor");
  const other = await browser.newContext({ viewport: { width: 1024, height: 768 } });
  const tablet = await other.newPage();
  await signIn(tablet, "jordan.price@grandriver.test");
  const refused = await tablet.evaluate(
    async ({ url, wo }) => {
      const s = await import(/* @vite-ignore */ url);
      for (let i = 0; i < 100 && !(s.getSnapshot().ready && s.getSnapshot().online); i++) await new Promise((r) => setTimeout(r, 100));
      try {
        await s.takeOutWorkOrder(wo);
        return "taken out";
      } catch (e) {
        return (e as Error).message;
      }
    },
    { url: STORE, wo: second.wo },
  );
  await other.close();
  expect(refused).toBe("Only the supervisor of this work order can take it out.");
});

test("slice 5.3: with Time per person off, one line for the work order under the supervisor", async ({ page }) => {
  const dana = await token(DANA);
  await rpc(dana, "jobs_set_time_per_person_on", { is_on: false });
  try {
    const priya = await token(PRIYA);
    const { wo } = await workOrder(priya, "Inspect slab");
    await signIn(page, AARON.email);
    const { packet, answer } = await workOnTablet(page, wo, [[120, null]]);
    expect(packet.time_per_person).toBe(false);
    expect(answer?.outcome, JSON.stringify(answer)).toBe("applied");
    const time = await api(`/rest/v1/jobs_field_work_v1?kind=eq.time&work_order_id=eq.${wo}&select=user_id,minutes`, { bearer: priya });
    expect(time.body).toEqual([{ user_id: AARON.id, minutes: 120 }]);
  } finally {
    await rpc(dana, "jobs_set_time_per_person_on", { is_on: true });
  }
});

test("slice 5.3: a work order the office recalls shows as recalled on the tablet", async ({ page }) => {
  const priya = await token(PRIYA);
  const { wo } = await workOrder(priya, "Disconnect power");
  await signIn(page, AARON.email);
  const checkoutId = await page.evaluate(
    async ({ url, wo }) => {
      const s = await import(/* @vite-ignore */ url);
      for (let i = 0; i < 100 && !(s.getSnapshot().ready && s.getSnapshot().online); i++) await new Promise((r) => setTimeout(r, 100));
      return (await s.takeOutWorkOrder(wo)).checkoutId as string;
    },
    { url: STORE, wo },
  );
  await rpc(priya, "jobs_mark_work_order_recalled", { work_order_id: wo, reason: "The crane is late." });
  const recalled = await page.evaluate(
    async ({ url, checkoutId }) => {
      const s = await import(/* @vite-ignore */ url);
      await s.syncNow();
      const job = s.getSnapshot().jobs.find((j: { checkoutId: string }) => j.checkoutId === checkoutId);
      return job?.recalled ?? null;
    },
    { url: STORE, checkoutId },
  );
  expect(recalled?.reason).toBe("The crane is late.");
});