import { expect, test, type Browser, type Page } from "@playwright/test";
import { api, GRAND_RIVER_ID, PEOPLE, resetDatabase, testPassword } from "./local";

/**
 * T10 (Phase 4 test gaps, 2026-12-18): two refusals proved only in the database until now, here
 * through the screens a person uses.
 * 1. Ask when the shop has used this month's AI allowance: refused with ai's sentence, and no
 *    answer is shown.
 * 2. Mark done when the assigned person's certification has expired by the done day. Slice 5.2
 *    (certifications warn, never block; Derek 2026-12-19, 5.2 approved 2026-12-20): no longer a
 *    refusal. The job is saved as done, and the Job page shows the warning naming the expired
 *    certification in the yellow box. Since audit D1/D5 (Derek 2026-12-24): "Nobody on this work
 *    order holds <cert> on <day>", plus the named line for people allowed to see it.
 * Changes the database (an allowance, a certification's expiry): resets before and after.
 */

test.beforeAll(() => resetDatabase());
test.afterAll(() => resetDatabase());

async function service<T>(path: string, init: { method?: string; body?: unknown } = {}): Promise<T> {
  const r = await api(path, { key: "service", ...init });
  expect(r.status, `${path}: ${JSON.stringify(r.body)}`).toBeLessThan(300);
  return r.body as T;
}

async function office(browser: Browser): Promise<Page> {
  const ctx = await browser.newContext({ viewport: { width: 1280, height: 800 } });
  const page = await ctx.newPage();
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(PEOPLE.priya.email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.getByTestId("screen-home").waitFor();
  return page;
}

test("T10: Ask is refused once the shop has used this month's AI allowance", async ({ browser }) => {
  // The seed's questions cost more than 1 cent this month: an allowance of 1 cent is used up.
  await service(`/rest/v1/ai_settings?client_id=eq.${GRAND_RIVER_ID}`, { method: "PATCH", body: { monthly_allowance_cents: 1 } });
  const page = await office(browser);
  await page.goto("/m/ai");
  await page.getByTestId("screen-ai-ask").waitFor();
  await page.getByLabel("Your question").fill("How many open jobs are there?");
  await page.getByRole("button", { name: "Ask", exact: true }).click();
  await expect(page.getByTestId("screen-ai-ask")).toContainText(
    /Your shop has used this month's AI allowance\. It resets on [A-Z][a-z]+ \d{1,2}\. Your admin can see the usage\./,
    { timeout: 20_000 },
  );
  await expect(page.getByRole("button", { name: "How I got this" })).toHaveCount(0);
  await page.context().close();
});

test("T10: Mark done is saved with a warning when the assigned person's certification has expired", async ({ browser }) => {
  // Job 1355 is scheduled to Aaron. Each certification its job type needs is made to expire
  // yesterday (the shop's date), as if it ran out after the job was scheduled.
  const [job] = await service<{ id: string; job_type_id: string }[]>(
    `/rest/v1/jobs?select=id,job_type_id&client_id=eq.${GRAND_RIVER_ID}&number=eq.1355`,
  );
  const [assigned] = await service<{ user_id: string }[]>(`/rest/v1/assignments?select=user_id&job_id=eq.${job.id}`);
  const kinds = (await service<{ kind_id: string }[]>(`/rest/v1/job_type_certifications?select=kind_id&job_type_id=eq.${job.job_type_id}`)).map((k) => k.kind_id);
  expect(kinds.length, "job 1355's type needs a certification").toBeGreaterThan(0);

  const page = await office(browser);
  await page.goto(`/m/jobs/job/${job.id}/done`);
  await page.getByTestId("screen-mark-done").waitFor();
  const today = await page.getByLabel("Done date").inputValue();
  const yesterday = new Date(Date.parse(`${today}T00:00:00Z`) - 86_400_000).toISOString().slice(0, 10);
  const expired = await service<unknown[]>(
    `/rest/v1/person_certifications?user_id=eq.${assigned.user_id}&kind_id=in.(${kinds.join(",")})`,
    { method: "PATCH", body: { expires_on: yesterday } },
  );
  expect(expired.length, "Aaron holds the certification the job needs").toBeGreaterThan(0);

  await page.reload();
  await page.getByTestId("screen-mark-done").waitFor();
  await page.getByLabel("Time worked: hours").fill("1");
  await page.getByRole("button", { name: "Mark done", exact: true }).click();
  await expect(page.getByTestId("job-done")).toBeVisible({ timeout: 15_000 });
  // Audit D1/D5 (Derek 2026-12-24): the unnamed warning, then the named line, which Priya (office)
  // may see.
  await expect(page.getByTestId("job-done-warnings")).toContainText(/Warning: Nobody on this work order holds .+ on/);
  await expect(page.getByTestId("job-done-warnings")).toContainText(/Aaron Little can't do this job on/);
  await expect(page.getByTestId("error-message")).toHaveCount(0);
  const [after] = await service<{ status: string }[]>(`/rest/v1/jobs?select=status&id=eq.${job.id}`);
  expect(after.status).toBe("done");
  await page.context().close();
});
