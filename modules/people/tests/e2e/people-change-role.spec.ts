import { expect, test, type Page } from "@playwright/test";
// In apps/web/tests this is "./local".
import { PEOPLE, resetDatabase, testPassword } from "../../../../apps/web/tests/local";

/**
 * Second exploratory pass #7, written by people for shell's apps/web/tests: Change role starts on
 * the person's current role, and pressing Change role with that role still chosen says "Pick a
 * different role." and saves nothing. It used to say "Saved. Jordan Price is now Tech."
 * The last test changes Jordan's role, so the file resets the database before and after itself.
 */

test.beforeAll(() => resetDatabase());
test.afterAll(() => resetDatabase());

const JORDAN = "/m/people/person/d1000000-0000-4000-8000-000000000008";
const PICK = "Pick a different role.";

/** Signs in as Dana, opens Jordan's page and the Change role box. Counts the role saves sent. */
async function openChangeRole(page: Page) {
  const saves: string[] = [];
  page.on("request", (r) => {
    if (r.method() === "POST" && r.url().includes("/rpc/foundation_set_person_role")) saves.push(r.postData() ?? "");
  });
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(PEOPLE.dana.email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: "Sign in" }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));
  await page.goto(JORDAN);
  await page.getByRole("button", { name: "Change role" }).click();
  const box = page.getByRole("dialog");
  return { saves, box, list: box.getByLabel("Role"), confirm: box.getByRole("button", { name: "Change role" }) };
}

test("#7: Change role starts on the person's current role", async ({ page }) => {
  const { list } = await openChangeRole(page);
  await expect(list).toHaveValue("tech");
  await expect(list.locator("option:checked")).toHaveText("Tech");
});

test("#7: the current role still chosen, or none: pick a different role, and nothing is saved", async ({ page }) => {
  const { saves, box, list, confirm } = await openChangeRole(page);
  await confirm.click();
  await expect(box.getByText(PICK, { exact: true })).toBeVisible();
  await list.selectOption("");
  await expect(box.getByText(PICK, { exact: true })).toHaveCount(0);
  await confirm.click();
  await expect(box.getByText(PICK, { exact: true })).toBeVisible();
  await expect(page.getByTestId("person-action-done")).toHaveCount(0);
  expect(saves, "role saves sent").toEqual([]);

  // Closed and opened again: the message is gone and the list is back on the current role.
  await box.getByRole("button", { name: "Cancel" }).click();
  await page.getByRole("button", { name: "Change role" }).click();
  await expect(box.getByText(PICK, { exact: true })).toHaveCount(0);
  await expect(list).toHaveValue("tech");
});

test("#7: a different role still saves, and is then the current one", async ({ page }) => {
  const { saves, box, list, confirm } = await openChangeRole(page);
  await list.selectOption("office");
  await confirm.click();
  await expect(page.getByTestId("person-action-done")).toHaveText("Saved. Jordan Price is now Office.");
  expect(saves.length, "role saves sent").toBe(1);
  await page.getByRole("button", { name: "Change role" }).click();
  await expect(list).toHaveValue("office");
  await confirm.click();
  await expect(box.getByText(PICK, { exact: true })).toBeVisible();
  expect(saves.length, "still only the one").toBe(1);
});
