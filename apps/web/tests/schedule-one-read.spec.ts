import { expect, test, type Page } from "@playwright/test";
import { testPassword } from "./local";

/**
 * Audit D8 (the overseer's note 2026-12-25; scheduling 0.9.2, main 6cc6c24): opening the Schedule
 * used to send three reads of the week (scheduling_work_order_v1), which tripled a slow first load.
 * On first load it must send exactly one, for the office Schedule and for a tech's My schedule.
 * Read only.
 */

const PRIYA = "priya.raman@grandriver.test";
const MARCUS = "marcus.bell@grandriver.test";

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));
}

for (const [who, email, title] of [
  ["office", PRIYA, "Schedule"],
  ["tech", MARCUS, "My schedule"],
] as const) {
  test(`D8: the ${who} ${title} sends one read of the week on first load`, async ({ page }) => {
    await signIn(page, email);
    const reads: string[] = [];
    page.on("request", (r) => {
      if (r.method() === "GET" && r.url().includes("/rest/v1/scheduling_work_order_v1")) reads.push(r.url());
    });
    await page.goto("/m/scheduling");
    await expect(page.getByRole("heading", { level: 1, name: title, exact: true })).toBeVisible({ timeout: 15_000 });
    await page.waitForLoadState("networkidle");
    // A late second read would come within a moment of the first.
    await page.waitForTimeout(1_500);
    expect(reads, `reads of scheduling_work_order_v1:\n${reads.join("\n")}`).toHaveLength(1);
  });
}
