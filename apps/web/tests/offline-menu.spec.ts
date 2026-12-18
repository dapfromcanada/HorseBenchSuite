import { expect, test, type Browser, type Page } from "@playwright/test";
import { testPassword } from "./local";

/**
 * Audit C10 (2026-12-17): a person saved on a device before Menu per person (foundation SPEC,
 * 2026-12-10) has no `in_menu` in the saved copy. Opened with no signal, a tech's menu must not
 * offer Money, and nobody loses an item they have online. Derek, 2026-12-17: only that rule; the
 * old copy can't say which modules are built, so an unbuilt one (Reports) may still show there.
 * Once the server can be reached the app re-reads foundation_my_modules() and saves it again
 * (lib/session.tsx). Reads only; changes nothing in the database.
 */

const SAVED_ME_KEY = "hbs.offline-me";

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

async function menuWords(page: Page): Promise<string[]> {
  const nav = page.getByRole("navigation", { name: "Menu" });
  await expect(nav.getByRole("link", { name: "Home", exact: true })).toBeVisible();
  return (await nav.getByRole("link").allInnerTexts()).map((t) => t.trim());
}

/** Signs in, notes the online menu, then reopens from a saved copy with no `in_menu`, server unreachable. */
async function oldSavedMenu(browser: Browser, email: string): Promise<{ online: string[]; offline: string[] }> {
  const ctx = await browser.newContext({ viewport: { width: 1280, height: 800 } });
  try {
    const page = await ctx.newPage();
    await page.goto("/sign-in");
    await page.getByLabel("Email").fill(email);
    await page.getByLabel("Password").fill(testPassword());
    await page.getByRole("button", { name: "Sign in" }).click();
    await page.getByTestId("screen-home").waitFor();
    await appKeptForOffline(page);
    const online = await menuWords(page);

    // What a device saved before Menu per person holds: the same rows with no in_menu.
    const stripped = await page.evaluate((key) => {
      const saved = JSON.parse(window.localStorage.getItem(key) ?? "null");
      if (!saved?.modules?.length) return 0;
      for (const m of saved.modules) delete m.in_menu;
      window.localStorage.setItem(key, JSON.stringify(saved));
      return saved.modules.length;
    }, SAVED_ME_KEY);
    expect(stripped).toBeGreaterThan(0);

    await page.route(/\/(rest|auth|storage|functions)\/v1\//, (route) => route.abort("internetdisconnected"));
    await page.reload();
    await page.getByTestId("screen-home").waitFor();
    return { online, offline: await menuWords(page) };
  } finally {
    await ctx.close();
  }
}

test("C10: a tech saved before Menu per person is not offered Money offline", async ({ browser }) => {
  const { online, offline } = await oldSavedMenu(browser, "tom.kowalczyk@grandriver.test");
  expect(online).not.toContain("Money");
  expect(offline).not.toContain("Money");
  expect(offline).toEqual(expect.arrayContaining(online));
});

test("C10: an admin saved before Menu per person still gets everything offline", async ({ browser }) => {
  const { online, offline } = await oldSavedMenu(browser, "dana.whitfield@grandriver.test");
  expect(online).toContain("Money");
  expect(offline).toEqual(expect.arrayContaining(online));
});
