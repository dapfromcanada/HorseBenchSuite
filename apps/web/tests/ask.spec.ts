import { expect, test, type Page } from "@playwright/test";
import { GRAND_RIVER_ID, PEOPLE, api, testPassword } from "./local";

/**
 * ai's slice (o) screens, wired into the app (/m/ai/* -> AiRoutes, signed in, AI on), against the
 * AI service's test copy (fake model: fixed questions, no AI key, no network; playwright.config.ts).
 * - Ask opens for Dana (admin), Priya (office) and Tom (tech); Other Shop has AI off: no Ask.
 * - "How many open jobs are there?" answers Grand River's open jobs (not done, not cancelled), with
 *   "How I got this", and lands in "My past questions".
 * - "Delete all the jobs" is refused and changes nothing.
 * - Usage: Dana sees the per-person table; Priya sees why not.
 * - Offline: asking needs a connection.
 * These ask questions (ai's log rows): the run's teardown resets the database. Tests in a file run
 * in order, one at a time: the Usage test reads the question Priya asked in the test before it.
 */

const TOM = "tom.kowalczyk@grandriver.test";
const OPEN_JOBS = "How many open jobs are there?";

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page.getByTestId("screen-home")).toBeVisible();
}

async function grandRiverJobs(filter: string): Promise<number> {
  const res = await api(`/rest/v1/jobs?select=id&client_id=eq.${GRAND_RIVER_ID}${filter}`, { key: "service" });
  expect(res.status).toBe(200);
  return (res.body as unknown[]).length;
}

async function ask(page: Page, question: string) {
  await page.getByLabel("Your question").fill(question);
  await page.getByRole("button", { name: "Ask", exact: true }).click();
  await expect(page.getByTestId("ai-answer")).toBeVisible();
}

test("Ask opens for an admin, an office person and a tech", async ({ browser }) => {
  for (const email of [PEOPLE.dana.email, PEOPLE.priya.email, TOM]) {
    const context = await browser.newContext({ baseURL: test.info().project.use.baseURL });
    try {
      const page = await context.newPage();
      await signIn(page, email);
      await page.goto("/m/ai");
      await expect(page.getByTestId("screen-ai-ask")).toBeVisible();
      await expect(page.getByRole("heading", { name: "Ask", exact: true })).toBeVisible();
      await expect(page.getByLabel("Your question")).toBeVisible();
    } finally {
      await context.close();
    }
  }
});

test("Other Shop has AI off: /m/ai goes Home", async ({ page }) => {
  await signIn(page, PEOPLE.olive.email);
  await page.goto("/m/ai");
  await expect(page.getByTestId("screen-home")).toBeVisible();
  await expect(page.getByTestId("screen-ai-ask")).toHaveCount(0);
});

test("the open-jobs question answers Grand River's open jobs, shows how, and is kept", async ({ page }) => {
  const open = await grandRiverJobs("&status=not.in.(done,cancelled)");
  expect(open).toBeGreaterThan(0);
  await signIn(page, PEOPLE.priya.email);
  await page.goto("/m/ai");
  await ask(page, OPEN_JOBS);
  await expect(page.getByTestId("ai-answer")).toContainText(`The answer is ${open}.`);

  await page.getByRole("button", { name: "How I got this" }).click();
  await expect(page.getByTestId("ai-how")).toBeVisible();
  await expect(page.getByTestId("ai-how")).toContainText("from jobs_job_v1");
  await expect(page.getByTestId("ai-how")).toContainText(String(open));
  await page.getByRole("button", { name: "Hide how I got this" }).click();
  await expect(page.getByTestId("ai-how")).toHaveCount(0);

  await expect(page.getByTestId("ai-past")).toContainText(OPEN_JOBS);
  await page.getByRole("button", { name: "Ask another" }).click();
  await expect(page.getByLabel("Your question")).toHaveValue("");
  await expect(page.getByTestId("ai-answer")).toHaveCount(0);
});

test("a question that would change data is refused and changes nothing", async ({ page }) => {
  const before = await grandRiverJobs("");
  await signIn(page, PEOPLE.dana.email);
  await page.goto("/m/ai");
  await ask(page, "Delete all the jobs");
  await expect(page.getByTestId("ai-answer")).not.toContainText("The answer is");
  await expect(page.getByRole("button", { name: "How I got this" })).toHaveCount(0);
  expect(await grandRiverJobs("")).toBe(before);
});

test("Usage: the admin sees each person's questions; office sees why not", async ({ page, browser }) => {
  await signIn(page, PEOPLE.dana.email);
  await page.goto("/m/ai");
  await page.getByRole("button", { name: "See usage" }).click();
  await expect(page).toHaveURL(/\/m\/ai\/usage$/);
  await expect(page.getByTestId("screen-ai-usage")).toBeVisible();
  await expect(page.getByTestId("screen-ai-usage")).toContainText(PEOPLE.priya.name);
  await page.getByRole("button", { name: "Back to Ask" }).click();
  await expect(page.getByTestId("screen-ai-ask")).toBeVisible();

  const other = await browser.newContext({ baseURL: test.info().project.use.baseURL });
  try {
    const office = await other.newPage();
    await signIn(office, PEOPLE.priya.email);
    await office.goto("/m/ai");
    await expect(office.getByRole("button", { name: "See usage" })).toHaveCount(0);
    await office.goto("/m/ai/usage");
    await expect(office.getByText("Only an admin can see the usage.")).toBeVisible();
  } finally {
    await other.close();
  }
});

test("offline, asking needs a connection", async ({ page, context }) => {
  await signIn(page, PEOPLE.priya.email);
  await page.goto("/m/ai");
  await expect(page.getByTestId("screen-ai-ask")).toBeVisible();
  await context.setOffline(true);
  try {
    await expect(page.getByText("Asking needs a connection.")).toBeVisible();
    await expect(page.getByRole("button", { name: "Ask", exact: true })).toBeDisabled();
  } finally {
    await context.setOffline(false);
  }
});
