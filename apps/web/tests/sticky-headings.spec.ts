import { expect, test, type Page } from "@playwright/test";
import { PEOPLE, testPassword } from "./local";

/**
 * Desktop lists scroll inside AppFrame's <main>. Scrolled, a list's column headings must sit at
 * the very top of that scrolling area, with no row showing above them (jobs' note 2026-12-12: they
 * stopped 32 px down, at main's padding, and rows drew in the gap). Checked on the Jobs list, the
 * longest seeded list, as Priya (office) on a desktop window.
 */

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page.getByTestId("screen-home")).toBeVisible();
}

test("scrolled, a desktop list's column headings sit at the very top", async ({ page }) => {
  await page.setViewportSize({ width: 1280, height: 800 });
  await signIn(page, PEOPLE.priya.email);
  await page.getByRole("navigation", { name: "Menu" }).getByRole("link", { name: "Jobs", exact: true }).click();
  await expect(page.getByTestId("screen-jobs")).toBeVisible();
  const heading = page.getByRole("columnheader", { name: "Job", exact: true });
  await expect(heading).toBeVisible();

  const main = page.locator("main");
  // Scroll well past the headings, but not past the end of a 50-row page.
  const scrolled = await main.evaluate((el) => {
    el.scrollTop = Math.min(600, el.scrollHeight - el.clientHeight);
    return el.scrollTop;
  });
  expect(scrolled).toBeGreaterThan(200);

  const mainTop = (await main.boundingBox())!.y;
  const headingTop = (await heading.boundingBox())!.y;
  expect(Math.round(headingTop)).toBe(Math.round(mainTop));

  // Nothing but the heading row at main's top edge: no job row drawn above the headings.
  const topRowIsHeading = await page.evaluate((y) => {
    const box = document.querySelector("main")!.getBoundingClientRect();
    const el = document.elementFromPoint(box.left + 40, y + 2);
    return Boolean(el?.closest("thead"));
  }, mainTop);
  expect(topRowIsHeading).toBe(true);
});
