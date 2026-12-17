import { expect, test, type BrowserContext, type Page } from "@playwright/test";
import { resetDatabase, testPassword } from "./local";

/**
 * The exploratory pass of 2026-12-12 (oversight/AUDIT_LOG.md, "Exploratory pass 2026-12-12"), on a
 * tablet as Tom with job 1354 taken out:
 *   E4  the device says online but the server can't be reached (barn Wi-Fi with no internet) and
 *       the page reloads: the offline app opens for the person saved here, like "offline", and
 *       the work is still there. With nobody saved here it is Sign in with a network error code,
 *       never SIGNIN-ACCOUNT-OFF.
 *   E5  offline, the Jobs menu item opens My jobs (the office list can't load with no signal).
 *   E13 Sign out with a job still out, online: says to finish it, not "Connect to the internet".
 * Changes the database (takes a job out): resets before and after.
 */

const TOM = "tom.kowalczyk@grandriver.test";
const JOB = 1354;

test.beforeAll(() => resetDatabase());
test.afterAll(() => resetDatabase());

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

/** Every call to the server fails at the network; the device itself stays "online". */
async function serverUnreachable(page: Page): Promise<void> {
  await page.route(/\/(rest|auth|storage|functions)\/v1\//, (route) => route.abort("internetdisconnected"));
}

const menuItem = (page: Page, name: string) => page.getByRole("navigation", { name: "Menu" }).getByRole("link", { name, exact: true });

test.describe.configure({ mode: "serial" });

let ctx: BrowserContext;
let page: Page;
let jobUrl = "";

test.beforeAll(async ({ browser }) => {
  ctx = await browser.newContext({ viewport: { width: 820, height: 1180 }, hasTouch: true, isMobile: true });
  page = await ctx.newPage();
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(TOM);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: "Sign in" }).click();
  await page.getByTestId("screen-home").waitFor();
  await page.goto("/m/jobs/tablet");
  await page.getByTestId("screen-my-jobs").waitFor();
  await page.getByTestId("scheduled-job-card").filter({ hasText: `Job ${JOB}` }).getByRole("button", { name: "Take out" }).click();
  await page.getByTestId("screen-tablet-job").waitFor();
  jobUrl = page.url();
  await appKeptForOffline(page);
  await page.reload();
  await page.getByTestId("screen-tablet-job").waitFor();
  await appKeptForOffline(page);
});

test.afterAll(async () => {
  await ctx?.close();
});

test("E13: online, Sign out with a job still out says to finish it", async () => {
  await page.goto("/");
  await page.getByTestId("screen-home").waitFor();
  await page.getByRole("button", { name: "Sign out" }).click();
  await expect(page.getByTestId("error-message")).toHaveText("1 job is still out on this tablet. Finish it in My jobs first.");
  await expect(page.getByTestId("screen-home")).toBeVisible();
});

test("E4: a reload with the server unreachable opens the offline app, not Sign in", async () => {
  await page.goto(jobUrl);
  await page.getByTestId("screen-tablet-job").waitFor();
  await serverUnreachable(page);
  await page.reload();
  await expect(page.getByTestId("screen-tablet-job")).toBeVisible();
  await expect(page.getByTestId("screen-sign-in")).toHaveCount(0);
  // The work is still here, and the menu still works with no server: Home shows Tom.
  await menuItem(page, "Home").click();
  await expect(page.getByTestId("home-name")).toHaveText("Tom Kowalczyk");

  // The server is back: a reload connects as usual (online, no sign-in).
  await page.unroute(/\/(rest|auth|storage|functions)\/v1\//);
  await page.reload();
  await expect(page.getByTestId("screen-home")).toBeVisible();
  await expect(page.getByTestId("home-name")).toHaveText("Tom Kowalczyk");
});

test("E4: with nobody saved on the device, Sign in says it can't reach the server, with a network code", async () => {
  await page.goto("/");
  await page.getByTestId("screen-home").waitFor();
  await serverUnreachable(page);
  await page.evaluate(() => window.localStorage.removeItem("hbs.offline-me"));
  await page.reload();
  await expect(page.getByTestId("screen-sign-in")).toBeVisible();
  await expect(page.getByTestId("error-message")).toHaveText("We can't reach the server. Check your connection and try again.");
  await expect(page.getByTestId("error-details")).toContainText("Error code: SIGNIN-NETWORK");
  await page.unroute(/\/(rest|auth|storage|functions)\/v1\//);
  // The saved session is still here: back online, a reload signs Tom straight in again.
  await page.reload();
  await expect(page.getByTestId("screen-home")).toBeVisible();
});

test("E5: offline, the Jobs menu item opens My jobs", async () => {
  await page.goto("/");
  await page.getByTestId("screen-home").waitFor();
  await ctx.setOffline(true);
  await menuItem(page, "Jobs").click();
  await expect(page.getByTestId("screen-my-jobs")).toBeVisible();
  await expect(page.getByTestId("scheduled-job-card").or(page.getByText(`Job ${JOB}`)).first()).toBeVisible();

  // Opened offline from a reload: the same.
  await page.goto("/");
  await page.getByTestId("screen-home").waitFor();
  await menuItem(page, "Jobs").click();
  await expect(page.getByTestId("screen-my-jobs")).toBeVisible();

  // Online again, Jobs is the office list as before.
  await ctx.setOffline(false);
  await page.evaluate(() => window.dispatchEvent(new Event("online")));
  await page.goto("/");
  await page.getByTestId("screen-home").waitFor();
  await menuItem(page, "Jobs").click();
  await expect(page.getByTestId("screen-jobs")).toBeVisible();
});
