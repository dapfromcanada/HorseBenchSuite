import { expect, test, type Page } from "@playwright/test";
import { api, resetDatabase, testPassword, tokenFor } from "./local";

/**
 * Audit D5 (scheduling's note 2026-12-24, the overseer agreed): the Schedule form with the
 * certifications permission off. Priya, with that switch off, can't know who holds what, so the
 * Person list must not say "missing", "expired" or "isn't valid"; Jordan is offered under "Show
 * everyone" only as "can't do this job"; saving him gives the warning, without his name. With the
 * switch back to the role's default, the box offers the reasons again.
 * Changes the database (Quotes required off, a new job, Priya's switch): resets before and after.
 */

const DANA = "dana.whitfield@grandriver.test";
const PRIYA = { email: "priya.raman@grandriver.test", id: "d1000000-0000-4000-8000-000000000002" };
const GR = "d1000000-0000-4000-8000-000000000000";
let jobId = "";

async function token(email: string): Promise<string> {
  try {
    return await tokenFor(email, testPassword());
  } catch (e) {
    if (!(e instanceof TypeError && e.message === "fetch failed")) throw e;
    return tokenFor(email, testPassword());
  }
}

async function call(email: string, path: string, method: string, body?: unknown): Promise<unknown> {
  const r = await api(path, { method, bearer: await token(email), body });
  expect(r.status, `${method} ${path}: ${JSON.stringify(r.body)}`).toBeLessThan(300);
  return r.body;
}

const one = (body: unknown) => (body as Record<string, unknown>[])[0];

async function certificationsSwitch(isOn: boolean | null) {
  await call(DANA, "/rest/v1/rpc/foundation_set_person_permission", "POST", { user_id: PRIYA.id, permission: "certifications", is_on: isOn });
}

/** The shop's date (Toronto) plus n days, as yyyy-mm-dd. */
function shopDay(n: number): string {
  const today = new Intl.DateTimeFormat("en-CA", { timeZone: "America/Toronto" }).format(new Date());
  const d = new Date(`${today}T12:00:00Z`);
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
}

test.beforeAll(async () => {
  test.setTimeout(180_000);
  await resetDatabase();
  await call(DANA, `/rest/v1/money_settings?client_id=eq.${GR}`, "PATCH", { quotes_required: false });
  const type = one(await call(PRIYA.email, "/rest/v1/job_types?name=eq.Hydraulic%20pump%20rebuild&select=id", "GET")) as { id: string };
  const source = one(await call(PRIYA.email, "/rest/v1/jobs?number=eq.1353&select=customer_id,site_id,equipment_id", "GET"));
  const job = one(
    await call(PRIYA.email, "/rest/v1/jobs?select=id", "POST", { ...source, job_type_id: type.id, description: "Pump rebuild, D5 test", due_on: null }),
  ) as { id: string };
  jobId = job.id;
  await certificationsSwitch(false);
});
test.afterAll(async () => {
  test.setTimeout(180_000);
  await resetDatabase();
});

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));
}

const optionTexts = (page: Page) => page.getByLabel("Person").locator("option").allTextContents();

test("D5: with certifications off, the Schedule form names nobody's missing certification and still warns", async ({ page }) => {
  try {
    await signIn(page, PRIYA.email);
    await page.goto(`/m/scheduling/job/${jobId}`);
    await expect(page.getByLabel("Day")).toBeVisible({ timeout: 15_000 });
    await page.getByLabel("Day").fill(shopDay(2));

    await expect.poll(() => optionTexts(page), { timeout: 15_000 }).toContainEqual(expect.stringContaining("Tom Kowalczyk"));
    expect((await optionTexts(page)).some((t) => t.includes("Jordan Price"))).toBe(false);

    const everyone = page.getByLabel("Show everyone", { exact: true });
    await expect(everyone).toBeVisible();
    await expect(page.getByText("Show everyone, with the reason they can't")).toHaveCount(0);
    await everyone.check();
    await expect.poll(() => optionTexts(page)).toContainEqual("Jordan Price: can't do this job");
    // Nobody else's reasons. Priya's own line still gives hers (her own record); asked of
    // scheduling and the overseer, 2026-12-31.
    for (const t of await optionTexts(page)) if (!t.startsWith("Priya Raman")) expect(t).not.toMatch(/missing|expired|isn't valid/);

    await page.getByLabel("Person").selectOption({ label: "Jordan Price: can't do this job" });
    await page.getByRole("button", { name: "Save schedule" }).click();
    const box = page.getByTestId("schedule-warnings");
    await expect(box).toContainText("Saved.", { timeout: 15_000 });
    await expect(box).toContainText("Warning: Nobody on this work order holds Hydraulics repair and Lockout/tagout on");
    await expect(box).not.toContainText("Jordan");
  } finally {
    await certificationsSwitch(null);
  }

  // The other way: the switch back to the role's default, and the reasons come back.
  await page.goto(`/m/scheduling/job/${jobId}`);
  await expect(page.getByLabel("Day")).toBeVisible({ timeout: 15_000 });
  await page.getByLabel("Day").fill(shopDay(3));
  const withReasons = page.getByLabel("Show everyone, with the reason they can't");
  await expect(withReasons).toBeVisible({ timeout: 15_000 });
  await withReasons.check();
  await expect
    .poll(async () => (await optionTexts(page)).find((t) => t.startsWith("Jordan Price")) ?? "")
    .toMatch(/^Jordan Price: .+/);
  expect((await optionTexts(page)).find((t) => t.startsWith("Jordan Price"))).not.toBe("Jordan Price: can't do this job");
});
