import { expect, test } from "@playwright/test";
import { api, GRAND_RIVER_ID, PEOPLE, testPassword } from "./local";

/**
 * jobs' Scans tab on the Work order page (jobs edd36f7, overseer 2027-01-01), with stations'
 * WorkOrderScans piece. The seed (data/stations.json) has one scan on Grand River's job 1001, work
 * order 1: Tom Kowalczyk's badge GR0005 at Bay 2, Start, OK, an hour ago. Dana (admin) opens that
 * work order, picks Scans and sees that one row. Reads only; changes nothing.
 */

test("Scans tab: Dana sees Tom's start at Bay 2 on job 1001, work order 1", async ({ page }) => {
  const found = await api(`/rest/v1/jobs?select=id&number=eq.1001&client_id=eq.${GRAND_RIVER_ID}`, { key: "service" });
  const rows = found.body as { id: string }[];
  expect(rows).toHaveLength(1);

  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(PEOPLE.dana.email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: /sign in/i }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));

  await page.goto(`/m/jobs/job/${rows[0].id}/work-orders/1`);
  await page.getByRole("tab", { name: "Scans", exact: true }).click({ timeout: 15_000 });
  const scans = page.getByTestId("work-order-scans");
  await expect(scans).toBeVisible();
  const row = scans.getByTestId("scan-row");
  await expect(row).toHaveCount(1);
  await expect(row).toContainText("Tom Kowalczyk");
  await expect(row).toContainText("Start");
  await expect(row).toContainText("Bay 2");
  await expect(row).toContainText("OK");
  await expect(scans.getByTestId("work-order-scans-empty")).toHaveCount(0);
});
