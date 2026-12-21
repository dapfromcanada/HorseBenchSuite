import { expect, test, type Page } from "@playwright/test";
import { api, resetDatabase, stack, testPassword, tokenFor } from "./local";

/**
 * Slice 5.4 (Derek approved 2026-12-21, oversight/SPEC_DRAFT_5_4_planning.md: "The tablet packet
 * carries the work order's documents and warnings, so they can be opened offline"). Priya adds a
 * work order with Aaron supervising to one of Tom's scheduled jobs, and two documents: one for the
 * work order, one for the whole job. On Aaron's tablet the store takes it out and keeps both
 * files; with the signal gone, both still open, byte for byte. Once the work order is sent back,
 * the files are gone from the tablet with it. Drives the store itself (the Documents tab is jobs').
 * Changes the database: resets before and after.
 */

const TOM = "d1000000-0000-4000-8000-000000000005";
const AARON = { email: "aaron.little@grandriver.test", id: "d1000000-0000-4000-8000-000000000006" };
const PRIYA = "priya.raman@grandriver.test";
const STORE = "/src/lib/offline/store.ts";
// A one-page blank PDF, as the seed uses: small, and a real PDF.
const PDF = [
  "%PDF-1.4",
  "1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj",
  "2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj",
  "3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 612 792]>>endobj",
  "trailer<</Root 1 0 R>>",
  "%%EOF",
].join("\n");

test.beforeAll(() => resetDatabase());
test.afterAll(() => resetDatabase());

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

/** As the Work order page does: the file to job-documents, then its row. Returns the document id. */
async function addDocument(priya: string, clientId: string, jobId: string, workOrderId: string | null, fileName: string, text: string) {
  const id = crypto.randomUUID();
  const path = `${clientId}/${jobId}/${id}.pdf`;
  const s = stack();
  const up = await fetch(`${s.API_URL}/storage/v1/object/job-documents/${path}`, {
    method: "POST",
    headers: { apikey: s.ANON_KEY, Authorization: `Bearer ${priya}`, "Content-Type": "application/pdf" },
    body: `${PDF}\n% ${text}\n`,
  });
  expect(up.status, await up.clone().text()).toBeLessThan(300);
  const row = await api("/rest/v1/work_order_documents", {
    method: "POST",
    bearer: priya,
    body: { id, job_id: jobId, work_order_id: workOrderId, kind: "instructions", file_name: fileName, storage_path: path },
  });
  expect(row.status, JSON.stringify(row.body)).toBeLessThan(300);
  return id;
}

test("slice 5.4: a work order's documents are kept on the tablet and open with no signal", async ({ page, context }) => {
  const priya = await tokenFor(PRIYA, testPassword());
  const today = new Date().toLocaleDateString("en-CA", { timeZone: "America/Toronto" });
  const rows = await api(`/rest/v1/scheduling_assignment_v1?user_id=eq.${TOM}&job_status=eq.scheduled&select=job_id&order=job_number`, { bearer: priya });
  const job = (rows.body as { job_id: string }[])[0];
  expect(job, JSON.stringify(rows.body)).toBeTruthy();
  const jobRow = await api(`/rest/v1/jobs?id=eq.${job.job_id}&select=client_id`, { bearer: priya });
  const clientId = (jobRow.body as { client_id: string }[])[0].client_id;
  const wo = (await rpc(priya, "jobs_save_work_order", {
    work_order_id: null, job_id: job.job_id, title: "Rig and move", work_on: today, start_time: null,
    expected_minutes: null, notes: null, kind_ids: [],
  })) as string;
  await rpc(priya, "scheduling_set_supervisor", { work_order_id: wo, user_id: AARON.id });
  const forWo = await addDocument(priya, clientId, job.job_id, wo, "Rigging plan.pdf", "rigging plan");
  const forJob = await addDocument(priya, clientId, job.job_id, null, "Site map.pdf", "site map");

  await signIn(page, AARON.email);
  const out = await page.evaluate(
    async ({ url, wo }) => {
      const s = await import(/* @vite-ignore */ url);
      for (let i = 0; i < 100 && !(s.getSnapshot().ready && s.getSnapshot().online); i++) await new Promise((r) => setTimeout(r, 100));
      const job = await s.takeOutWorkOrder(wo);
      return { checkoutId: job.checkoutId as string, documents: s.documentsFor(job.checkoutId) };
    },
    { url: STORE, wo },
  );
  const byName = Object.fromEntries(
    (out.documents as { id: string; file_name: string; work_order_id: string | null; onTablet: boolean }[]).map((d) => [d.file_name, d]),
  );
  expect(byName["Rigging plan.pdf"]).toMatchObject({ id: forWo, work_order_id: wo, onTablet: true });
  expect(byName["Site map.pdf"]).toMatchObject({ id: forJob, work_order_id: null, onTablet: true });

  // No signal: both open from the tablet, with the very bytes that were uploaded.
  await context.setOffline(true);
  const opened = await page.evaluate(
    async ({ url, checkoutId, ids }) => {
      const s = await import(/* @vite-ignore */ url);
      const texts: string[] = [];
      for (const id of ids) texts.push(await (await fetch(await s.openDocument(checkoutId, id))).text());
      return { texts, online: s.getSnapshot().online };
    },
    { url: STORE, checkoutId: out.checkoutId, ids: [forWo, forJob] },
  );
  expect(opened.online).toBe(false);
  expect(opened.texts[0]).toContain("% rigging plan");
  expect(opened.texts[1]).toContain("% site map");
  expect(opened.texts[0].startsWith("%PDF-1.4")).toBe(true);

  // Back online, the work order goes back done: its documents leave the tablet with it.
  await context.setOffline(false);
  const after = await page.evaluate(
    async ({ url, checkoutId }) => {
      const s = await import(/* @vite-ignore */ url);
      for (let i = 0; i < 100 && !s.getSnapshot().online; i++) await new Promise((r) => setTimeout(r, 100));
      const today = new Date().toLocaleDateString("en-CA", { timeZone: "America/Toronto" });
      await s.addTime(checkoutId, 60);
      await s.finish(checkoutId, today);
      await s.syncNow();
      const kept = await new Promise<number>((resolve, reject) => {
        const req = indexedDB.open("hbs-offline");
        req.onsuccess = () => {
          const count = req.result.transaction("documents").objectStore("documents").count();
          count.onsuccess = () => resolve(count.result);
          count.onerror = () => reject(count.error);
        };
        req.onerror = () => reject(req.error);
      });
      return { jobs: s.getSnapshot().jobs.length, documents: s.documentsFor(checkoutId).length, kept };
    },
    { url: STORE, checkoutId: out.checkoutId },
  );
  expect(after).toEqual({ jobs: 0, documents: 0, kept: 0 });
});

test("slice 5.4: a file that didn't come at check-out says so with no signal, and comes with signal", async ({ page, context }) => {
  const priya = await tokenFor(PRIYA, testPassword());
  const today = new Date().toLocaleDateString("en-CA", { timeZone: "America/Toronto" });
  const rows = await api(`/rest/v1/scheduling_assignment_v1?user_id=eq.${TOM}&job_status=eq.scheduled&select=job_id&order=job_number`, { bearer: priya });
  const job = (rows.body as { job_id: string }[])[0];
  const jobRow = await api(`/rest/v1/jobs?id=eq.${job.job_id}&select=client_id`, { bearer: priya });
  const clientId = (jobRow.body as { client_id: string }[])[0].client_id;
  const wo = (await rpc(priya, "jobs_save_work_order", {
    work_order_id: null, job_id: job.job_id, title: "Set, level, anchor", work_on: today, start_time: null,
    expected_minutes: null, notes: null, kind_ids: [],
  })) as string;
  await rpc(priya, "scheduling_set_supervisor", { work_order_id: wo, user_id: AARON.id });
  const doc = await addDocument(priya, clientId, job.job_id, wo, "Anchor layout.pdf", "anchor layout");

  await signIn(page, AARON.email);
  // The file doesn't come at check-out (the download fails); the packet is kept all the same.
  await page.route("**/storage/v1/object/**/job-documents/**", (route) => route.abort());
  const checkoutId = await page.evaluate(
    async ({ url, wo }) => {
      const s = await import(/* @vite-ignore */ url);
      for (let i = 0; i < 100 && !(s.getSnapshot().ready && s.getSnapshot().online); i++) await new Promise((r) => setTimeout(r, 100));
      return (await s.takeOutWorkOrder(wo)).checkoutId as string;
    },
    { url: STORE, wo },
  );
  await page.unroute("**/storage/v1/object/**/job-documents/**");

  await context.setOffline(true);
  const offline = await page.evaluate(
    async ({ url, checkoutId, doc }) => {
      const s = await import(/* @vite-ignore */ url);
      const onTablet = s.documentsFor(checkoutId).find((d: { id: string }) => d.id === doc)?.onTablet ?? null;
      try {
        await s.openDocument(checkoutId, doc);
        return { onTablet, said: "opened" };
      } catch (e) {
        return { onTablet, said: (e as Error).message };
      }
    },
    { url: STORE, checkoutId, doc },
  );
  expect(offline).toEqual({
    onTablet: false,
    said: "This document can't be opened without signal yet. Try again when you have signal.",
  });

  await context.setOffline(false);
  const online = await page.evaluate(
    async ({ url, checkoutId, doc }) => {
      const s = await import(/* @vite-ignore */ url);
      for (let i = 0; i < 100 && !s.getSnapshot().online; i++) await new Promise((r) => setTimeout(r, 100));
      const text = await (await fetch(await s.openDocument(checkoutId, doc))).text();
      return { text, onTablet: s.documentsFor(checkoutId).find((d: { id: string }) => d.id === doc)?.onTablet ?? null };
    },
    { url: STORE, checkoutId, doc },
  );
  expect(online.text).toContain("% anchor layout");
  expect(online.onTablet).toBe(true);
});
