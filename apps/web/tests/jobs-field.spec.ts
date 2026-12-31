import { expect, test, type Browser, type Page } from "@playwright/test";
import { resetDatabase, testPassword } from "./local";

/**
 * jobs' slice (j) screens (modules/jobs/SPEC.md Phase 2 "The tablet", "Screens (office)"), written
 * by jobs for shell's apps/web/tests (jobs can't place files here). Steps checked by hand on
 * jobs/phase2 (f2a93c5 + field screens) with the same locators, 2026-12-07.
 *
 * Seed facts used: Tom Kowalczyk has job 1354 scheduled (Conveyor belt replacement, Lockout/tagout,
 * certified); job 1352 has a needs-review check-in (recalled before the work arrived); 1335 an
 * applied one. Run in the screens-tablet project (touch) except where a context is made here.
 * The steps change the database (1354 taken out, finished; 1352 reviewed): run once per reset.
 * shell: placed in the "field" project, which resets before and after each file (2026-12-07).
 */

test.beforeAll(() => resetDatabase());
test.afterAll(() => resetDatabase());

const TOM = "tom.kowalczyk@grandriver.test";
const PRIYA = "priya.raman@grandriver.test";
const PHOTO = Buffer.from(
  // an 8x8 blue JPEG (made with System.Drawing)
  "/9j/4AAQSkZJRgABAQEAYABgAAD/2wBDAAMCAgMCAgMDAwMEAwMEBQgFBQQEBQoHBwYIDAoMDAsKCwsNDhIQDQ4RDgsLEBYQERMUFRUVDA8XGBYUGBIUFRT/2wBDAQMEBAUEBQkFBQkUDQsNFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBQUFBT/wAARCAAIAAgDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDEooor9dPyQ//Z",
  "base64",
);

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));
}

async function jobHref(page: Page, n: number): Promise<string> {
  await page.goto("/m/jobs");
  await page.getByTestId("screen-jobs").waitFor();
  return (await page.getByRole("link", { name: `Job ${n}`, exact: true }).first().getAttribute("href")) ?? "";
}

const tab = (page: Page, name: string) => page.getByRole("tab", { name, exact: true });

async function tablet(browser: Browser) {
  const ctx = await browser.newContext({ viewport: { width: 820, height: 1180 }, hasTouch: true, isMobile: true });
  return { ctx, page: await ctx.newPage() };
}

test.describe.serial("jobs field screens and office additions", () => {
  test("office: Needs review filter, Field work tab, Reviewed with a note", async ({ browser }) => {
    const ctx = await browser.newContext({ viewport: { width: 1280, height: 800 } });
    const page = await ctx.newPage();
    await signIn(page, PRIYA);
    await page.goto("/m/jobs");
    await page.getByTestId("job-row").first().waitFor();
    await page.selectOption("#job-status", "needs_review");
    await expect(page.getByTestId("job-row")).toHaveCount(1);
    await expect(page.getByTestId("job-row")).toContainText("Job 1352");

    await page.goto(await jobHref(page, 1352));
    await expect(page.getByTestId("job-needs-review")).toHaveText("Needs review");
    await tab(page, "Field work").click();
    await expect(page.getByTestId("field-work-problems")).toContainText("before this work arrived.");
    await page.getByRole("button", { name: "Reviewed" }).click();
    await page.getByLabel("Note (optional)").fill("Called Sofia; redo next visit.");
    await page.getByRole("dialog").getByRole("button", { name: "Reviewed" }).click();
    await expect(page.getByTestId("field-work-reviewed")).toContainText("Note: Called Sofia; redo next visit.");
    await expect(page.getByTestId("job-needs-review")).toHaveCount(0);

    await page.goto(await jobHref(page, 1335));
    await tab(page, "Field work").click();
    await expect(page.getByTestId("field-time")).toHaveCount(2);
    await ctx.close();
  });

  test("phone: no Take out, the SPEC's sentence instead", async ({ browser }) => {
    const ctx = await browser.newContext({ viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: true });
    const page = await ctx.newPage();
    await signIn(page, TOM);
    await page.goto("/m/jobs/tablet");
    await page.getByTestId("screen-my-jobs").waitFor();
    await expect(page.getByTestId("use-tablet")).toHaveText("Use a tablet to take a job out. On a phone, mark it done online.");
    await expect(page.getByRole("button", { name: "Take out" })).toHaveCount(0);
    await ctx.close();
  });

  test("tablet: take out, the office sees Out and can recall, take out again, work offline, finish, synced once", async ({ browser }) => {
    const { ctx, page } = await tablet(browser);
    await signIn(page, TOM);
    await page.goto("/m/jobs/tablet");
    await expect(page.getByTestId("offline-banner")).toHaveText("Online · All synced");
    const card = page.getByTestId("scheduled-job-card").filter({ hasText: "Job 1354" });
    await card.getByRole("button", { name: "Take out" }).click();
    await page.getByTestId("screen-tablet-job").waitFor();

    // The office sees it out, and Recall opens scheduling's dialog ("Keep it out" leaves it).
    const office = await browser.newContext({ viewport: { width: 1280, height: 800 } });
    const p2 = await office.newPage();
    await signIn(p2, PRIYA);
    await p2.goto(await jobHref(p2, 1354));
    await expect(p2.getByTestId("job-out")).toContainText("Out on Tom Kowalczyk's tablet since ");
    await expect(p2.getByRole("button", { name: "Edit job" })).toHaveCount(0);
    await p2.getByRole("button", { name: "Recall", exact: true }).click();
    await expect(p2.getByRole("dialog")).toContainText("Recall job 1354 from Tom Kowalczyk's tablet?");
    await p2.getByRole("button", { name: "Keep it out" }).click();
    await office.close();

    // Offline: 3.5 h, a note, a photo, finish.
    await ctx.setOffline(true);
    await expect(page.getByTestId("offline-banner")).toHaveText("Offline · 1 job not synced");
    await tab(page, "Time").click();
    await page.getByLabel("Hours").fill("3");
    await page.getByLabel("Minutes").fill("30");
    await page.getByRole("button", { name: "Add time" }).click();
    await expect(page.getByTestId("tablet-time-total")).toHaveText("Total: 3 h 30 min");
    await tab(page, "Notes").click();
    await page.getByRole("button", { name: "Add note" }).click();
    await expect(page.getByText("A note can't be empty.")).toBeVisible();
    await page.getByLabel("Note", { exact: true }).fill("Replaced the belt; tracking checked.");
    await page.getByRole("button", { name: "Add note" }).click();
    await expect(page.getByTestId("tablet-note")).toHaveCount(1);
    await tab(page, "Photos").click();
    // Audit C4: pictures only, up to 10 MB. A program, a text file and an 11 MB picture are refused
    // before they're saved, with Derek's sentence; nothing is added.
    const onlyPhotos = "Only photos can be added (JPEG, PNG, HEIC or WebP), up to 10 MB.";
    await page.getByTestId("take-photo").setInputFiles({ name: "tool.exe", mimeType: "application/x-msdownload", buffer: Buffer.from("MZ") });
    await expect(page.getByText(onlyPhotos)).toBeVisible();
    await page.getByTestId("take-photo").setInputFiles({ name: "notes.txt", mimeType: "text/plain", buffer: Buffer.from("not a photo") });
    await expect(page.getByText(onlyPhotos)).toBeVisible();
    await page.getByTestId("take-photo").setInputFiles({ name: "big.jpg", mimeType: "image/jpeg", buffer: Buffer.concat([PHOTO, Buffer.alloc(11 * 1024 * 1024)]) });
    await expect(page.getByText(onlyPhotos)).toBeVisible();
    await expect(page.getByTestId("tablet-photo")).toHaveCount(0);
    await page.getByTestId("take-photo").setInputFiles({ name: "belt.jpg", mimeType: "image/jpeg", buffer: PHOTO });
    await expect(page.getByText(onlyPhotos)).toHaveCount(0);
    await expect(page.getByTestId("tablet-photo")).toHaveCount(1);
    await page.getByRole("button", { name: "Finish job" }).click();
    await page.getByRole("dialog").getByRole("button", { name: "Finish job" }).click();
    await expect(page.getByTestId("tablet-finished")).toContainText("Finished on ");
    await expect(page.getByTestId("offline-banner")).toHaveText("Offline · 1 job not synced");

    // Back online: synced, gone from the tablet.
    await ctx.setOffline(false);
    await page.evaluate(() => window.dispatchEvent(new Event("online")));
    await expect(page.getByTestId("offline-banner")).toHaveText("Online · All synced", { timeout: 20_000 });
    await page.goto("/m/jobs/tablet");
    await expect(page.getByTestId("tablet-job-card")).toHaveCount(0);
    await ctx.close();
  });
});
