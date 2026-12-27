import { expect, test, type Page } from "@playwright/test";
// Placed here by shell from modules/people/tests/e2e (people ff76078, not-found page); the import is "./local" here.
import { PEOPLE, testPassword } from "./local";

/**
 * Explore phase 5 #19, written by people for shell's apps/web/tests: a wrong address under
 * /m/people/ no longer jumps to the People list with no message. It shows the shared "We couldn't
 * find that page.", for an admin and for a tech, and the address stays as typed.
 * Doesn't change the database.
 */

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: "Sign in" }).click();
  await page.waitForURL((u) => !u.pathname.startsWith("/sign-in"));
}

const WRONG = ["/m/people/no-such-page", "/m/people/person", "/m/people/matrix/x", "/m/people/person/x/y/z"];

for (const [who, email] of [
  ["an admin", PEOPLE.dana.email],
  ["a tech", "tom.kowalczyk@grandriver.test"],
] as const) {
  test(`${who} at a wrong People address is told so, and can go Home`, async ({ page }) => {
    await signIn(page, email);
    for (const path of WRONG) {
      await page.goto(path);
      await expect(page.getByTestId("screen-not-found")).toContainText("We couldn't find that page.");
      await expect(page.getByTestId("screen-people")).toHaveCount(0);
      expect(new URL(page.url()).pathname).toBe(path);
    }
    await page.getByTestId("screen-not-found").getByRole("link", { name: "Home" }).click();
    await expect(page.getByTestId("screen-not-found")).toHaveCount(0);
    expect(new URL(page.url()).pathname).toBe("/");
  });
}

test("the real People addresses still open", async ({ page }) => {
  await signIn(page, PEOPLE.dana.email);
  for (const [path, screen] of [
    ["/m/people", "screen-people"],
    ["/m/people/", "screen-people"],
    ["/m/people/certifications", "screen-kinds"],
    ["/m/people/matrix", "screen-matrix"],
  ] as const) {
    await page.goto(path);
    await expect(page.getByTestId(screen)).toBeVisible();
    await expect(page.getByTestId("screen-not-found")).toHaveCount(0);
  }
});
