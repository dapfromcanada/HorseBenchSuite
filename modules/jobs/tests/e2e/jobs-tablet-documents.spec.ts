import { expect, test, type Page } from "@playwright/test";
// In apps/web/tests this is "./local".
import { api, resetDatabase, stack, testPassword, tokenFor } from "../../../../apps/web/tests/local";

/**
 * Slice 5.4 (Derek approved 2026-12-21: "The tablet packet carries the work order's documents and
 * warnings, so they can be opened offline"). The tablet's Documents tab, through shell's offline store.
 * 1. Priya adds a work order with Aaron supervising to one of Tom's scheduled jobs, with a document
 *    for the work order and one for the whole job. Aaron takes it out: both say "On tablet". With the
 *    network off, Open shows each one's own file.
 * 2. A file that didn't come at take-out has no "On tablet"; with the network off, Open says
 *    "This document can't be opened without signal yet. Try again when you have signal."; back
 *    online, Open shows it and it says "On tablet".
 * Changes the database: resets before and after.
 */

const TOM = "d1000000-0000-4000-8000-000000000005";
const AARON = { email: "aaron.little@grandriver.test", id: "d1000000-0000-4000-8000-000000000006" };
const PRIYA = "priya.raman@grandriver.test";
const NO_SIGNAL = "This document can't be opened without signal yet. Try again when you have signal.";
const STORE = "/src/lib/offline/store.ts";
const DOWNLOADS ="**/storage/v1/object/**/job-documents/**";
// A one-page blank PDF: small, and a real PDF.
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

async function shot(page: Page, name: string) {
  if (process.env.HBS_SHOTS) await page.screenshot({ path: `${process.env.HBS_SHOTS}/${name}.png`, fullPage: true });
}

const today = () => new Date().toLocaleDateString("en-CA", { timeZone: "America/Toronto" });

/** A new work order on Tom's first scheduled job, today, with Aaron supervising. */
async function workOrder(priya: string, title: string) {
  const rows = await api(`/rest/v1/scheduling_assignment_v1?user_id=eq.${TOM}&job_status=eq.scheduled&select=job_id&order=job_number`, { bearer: priya });
  const job = (rows.body as { job_id: string }[])[0];
  expect(job, JSON.stringify(rows.body)).toBeTruthy();
  const jobRow = await api(`/rest/v1/jobs?id=eq.${job.job_id}&select=client_id`, { bearer: priya });
  const clientId = (jobRow.body as { client_id: string }[])[0].client_id;
  const wo = (await rpc(priya, "jobs_save_work_order", {
    work_order_id: null, job_id: job.job_id, title, work_on: today(), start_time: null,
    expected_minutes: null, notes: null, kind_ids: [],
  })) as string;
  await rpc(priya, "scheduling_set_supervisor", { work_order_id: wo, user_id: AARON.id });
  return { wo, jobId: job.job_id, clientId };
}

/** As the Work order page does: the file to job-documents, then its row. */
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
}

/** Aaron takes the work order out from My jobs and opens its Documents tab. */
async function takeOutAndOpenDocuments(page: Page, title: string) {
  await page.goto("/m/jobs/tablet");
  const card = page.locator('[data-testid="scheduled-job-row"]:visible, [data-testid="scheduled-job-card"]:visible').filter({ hasText: title });
  await card.getByRole("button", { name: "Take out" }).click({ timeout: 15_000 });
  await page.getByTestId("screen-tablet-job").waitFor();
  await page.getByRole("tab", { name: "Documents" }).click();
  await page.getByTestId("tablet-documents").waitFor();
}

const docCard = (page: Page, fileName: string) => page.getByTestId("tablet-document").filter({ hasText: fileName });

/**
 * Every address the screen opens in a new window, kept in the page (headless Chromium saves a PDF
 * instead of showing it, so the window itself can't be read).
 */
async function recordOpens(page: Page) {
  await page.addInitScript(() => {
    const w = window as unknown as { __opened: string[] };
    w.__opened = [];
    window.open = (url?: string | URL) => {
      w.__opened.push(String(url ?? ""));
      return null;
    };
  });
}
const opened = (page: Page) => page.evaluate(() => (window as unknown as { __opened: string[] }).__opened.length);

/** Tap Open; returns the text of the file at the address the screen opened (a file kept on the tablet). */
async function openAndRead(page: Page, fileName: string): Promise<string> {
  const before = await opened(page);
  await docCard(page, fileName).getByRole("button", { name: "Open" }).click();
  await expect.poll(() => opened(page)).toBe(before + 1);
  const url = await page.evaluate(() => (window as unknown as { __opened: string[] }).__opened.at(-1) ?? "");
  expect(url).toMatch(/^blob:/);
  return page.evaluate(async (u) => (await fetch(u)).text(), url);
}

test("slice 5.4: the tablet's Documents tab opens files kept on the tablet with the network off", async ({ page, context }) => {
  const priya = await tokenFor(PRIYA, testPassword());
  const { wo, jobId, clientId } = await workOrder(priya, "Rig and move");
  await addDocument(priya, clientId, jobId, wo, "Rigging plan.pdf", "rigging plan");
  await addDocument(priya, clientId, jobId, null, "Site map.pdf", "site map");

  await recordOpens(page);
  await signIn(page, AARON.email);
  await takeOutAndOpenDocuments(page, "Rig and move");
  await expect(docCard(page, "Rigging plan.pdf")).toContainText("This work order. On tablet.");
  await expect(docCard(page, "Site map.pdf")).toContainText("Whole job. On tablet.");

  await context.setOffline(true);
  const plan = await openAndRead(page, "Rigging plan.pdf");
  expect(plan.startsWith("%PDF-1.4")).toBe(true);
  expect(plan).toContain("% rigging plan");
  expect(await openAndRead(page, "Site map.pdf")).toContain("% site map");
  await expect(page.getByTestId("tablet-document-problem")).toHaveCount(0);
  await shot(page, "tablet-documents-offline");
  await context.setOffline(false);
});

test("slice 5.4: a file not on the tablet says so with the network off, and opens once there's signal", async ({ page, context }) => {
  const priya = await tokenFor(PRIYA, testPassword());
  const { wo, jobId, clientId } = await workOrder(priya, "Set, level, anchor");
  await addDocument(priya, clientId, jobId, wo, "Anchor layout.pdf", "anchor layout");

  await recordOpens(page);
  await signIn(page, AARON.email);
  // The file doesn't come at take-out; the work order is taken out all the same.
  await page.route(DOWNLOADS, (route) => route.abort());
  await takeOutAndOpenDocuments(page, "Set, level, anchor");
  await page.unroute(DOWNLOADS);
  await expect(docCard(page, "Anchor layout.pdf")).toContainText("This work order.");
  await expect(docCard(page, "Anchor layout.pdf").getByTestId("tablet-document-kept")).toHaveCount(0);

  await context.setOffline(true);
  await docCard(page, "Anchor layout.pdf").getByRole("button", { name: "Open" }).click();
  await expect(page.getByTestId("tablet-document-problem")).toHaveText(NO_SIGNAL);
  expect(await opened(page)).toBe(0);
  await shot(page, "tablet-documents-no-signal");

  await context.setOffline(false);
  // The store counts as online once the server has answered again.
  await expect
    .poll(() => page.evaluate(async (url) => (await import(/* @vite-ignore */ url)).getSnapshot().online as boolean, STORE), { timeout: 15_000 })
    .toBe(true);
  expect(await openAndRead(page, "Anchor layout.pdf")).toContain("% anchor layout");
  await expect(page.getByTestId("tablet-document-problem")).toHaveCount(0);
  await expect(docCard(page, "Anchor layout.pdf")).toContainText("This work order. On tablet.");
});
