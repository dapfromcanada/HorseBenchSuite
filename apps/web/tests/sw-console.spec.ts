import { expect, test } from "@playwright/test";

/**
 * X8 (explore pass 2, 2026-12-18, bug 8): every page load showed "An unknown error occurred when
 * fetching the script." in the console (the service worker, public/sw.js). A load of the app, a
 * reload under the service worker and a page address opened directly show no console error.
 * Reads only; signs nobody in.
 */

test("X8: loading the app logs no console error (service worker included)", async ({ browser }) => {
  const ctx = await browser.newContext({ viewport: { width: 820, height: 1180 }, hasTouch: true, isMobile: true });
  const page = await ctx.newPage();
  const errors: string[] = [];
  page.on("console", (m) => {
    if (m.type() === "error") errors.push(m.text());
  });
  page.on("pageerror", (e) => errors.push(e.message));

  await page.goto("/sign-in");
  await page.getByTestId("screen-sign-in").waitFor();
  await expect.poll(() => page.evaluate(() => Boolean(navigator.serviceWorker.controller)), { timeout: 30_000 }).toBe(true);
  await page.reload();
  await page.getByTestId("screen-sign-in").waitFor();
  await page.goto("/m/jobs");
  await page.getByTestId("screen-sign-in").waitFor();
  // Let a late service-worker update check finish and log, if it was going to.
  await page.waitForTimeout(3_000);
  console.log(`console errors seen: ${JSON.stringify(errors)}`);
  expect(errors).toEqual([]);
  await ctx.close();
});
