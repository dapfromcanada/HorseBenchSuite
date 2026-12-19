import { expect, test, type Page, type Route } from "@playwright/test";
import { testPassword } from "./local";

/**
 * X7 (explore pass 2, 2026-12-18, bugs 2 and 3): the server takes the request but never answers (a
 * paused gateway, barn Wi-Fi that hangs). A reload stayed on "Loading…" for 40 s and more, where a
 * server that refuses at once opens the offline copy (offline-reload.spec.ts, E4). It must open the
 * offline copy after a short wait too, and when the server answers again the app is online as usual.
 * Reads only; changes nothing in the database.
 */

const SERVER = /\/(rest|auth|storage|functions)\/v1\//;

async function appKeptForOffline(page: Page): Promise<void> {
  await expect
    .poll(
      () =>
        page.evaluate(async () => {
          if (!navigator.serviceWorker.controller) return false;
          return Boolean(await caches.match("/", { ignoreVary: true }));
        }),
      { timeout: 30_000 },
    )
    .toBe(true);
}

test("X7: a reload while the server hangs opens the offline copy within a few seconds", async ({ browser }) => {
  test.setTimeout(120_000);
  const ctx = await browser.newContext({ viewport: { width: 820, height: 1180 }, hasTouch: true, isMobile: true });
  const page = await ctx.newPage();
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill("tom.kowalczyk@grandriver.test");
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: "Sign in" }).click();
  await page.getByTestId("screen-home").waitFor();
  await appKeptForOffline(page);

  // Every call to the server is held and never answered; the device still says "online".
  const held: Route[] = [];
  await page.route(SERVER, (route) => {
    held.push(route);
  });
  await page.reload();
  await expect(page.getByTestId("screen-home")).toBeVisible({ timeout: 15_000 });
  await expect(page.getByTestId("home-name")).toHaveText("Tom Kowalczyk");
  await expect(page.getByTestId("screen-sign-in")).toHaveCount(0);

  // The server answers again: the held calls go through and the next reload is online as usual.
  await page.unroute(SERVER);
  await Promise.all(held.map((r) => r.continue().catch(() => undefined)));
  await page.reload();
  await expect(page.getByTestId("screen-home")).toBeVisible();
  // Online, the Jobs menu item opens the office list (offline it opens My jobs: E5).
  await page.getByRole("navigation", { name: "Menu" }).getByRole("link", { name: "Jobs", exact: true }).click();
  await expect(page.getByTestId("screen-jobs")).toBeVisible();
  await ctx.close();
});
