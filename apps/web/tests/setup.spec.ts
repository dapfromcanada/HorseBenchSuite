/**
 * Slice (d) end to end on the seeded LOCAL stack (modules/foundation/SPEC.md, "Screens"): the menu
 * comes from foundation_my_modules(); the Setup list and Business details are for admins only and
 * only for signed-in people; a business that isn't set up sends its admin to "Finish setting up",
 * and finishing Business details marks the step done. Hosted copy (3000).
 */
import { expect, test, type Page } from "@playwright/test";
import {
  api,
  GRAND_RIVER,
  GRAND_RIVER_ID,
  OTHER_SHOP,
  OTHER_SHOP_DETAILS,
  OTHER_SHOP_ID,
  PEOPLE,
  setBusinessDetails,
  testPassword,
  tokenFor,
} from "./local";

test.describe.configure({ mode: "serial" });

const ADMIN_ONLY = "Only an admin can change business details. Ask your admin.";
const SETUP_ADMIN_ONLY = "Only an admin can see the setup list. Ask your admin.";
const STILL_SETTING_UP = "Your admin is still setting up the business.";
// A tech (Derek, DECISIONS 2026-12-10, finding 62: no Money item for a tech). Since Menu per person
// (foundation SPEC, 2026-12-10) the database says so: Money's in_menu is false for a tech.
const TOM = "tom.kowalczyk@grandriver.test";
const OFFICE_ONLY = "Only the office can see invoices.";

/** A tech's menu: what foundation_my_modules() marks in_menu, which leaves out Money. */
async function techModules(email: string): Promise<string[]> {
  const rows = await myModuleRows(email);
  expect(rows.map((m) => m.code)).toContain("money"); // on for the business: in_menu leaves it out
  expect(rows.find((m) => m.code === "money")?.in_menu).toBe(false);
  return rows.filter((m) => m.in_menu).map((m) => m.name);
}

async function signIn(page: Page, email: string) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: "Sign in" }).click();
  await expect(page.getByTestId("screen-home")).toBeVisible();
}

async function signOut(page: Page) {
  await page.goto("/");
  await page.getByRole("button", { name: "Sign out" }).click();
  await expect(page.getByTestId("screen-sign-in")).toBeVisible();
}

/**
 * Slice 5.5: with "Quotes required" on (the default) an admin or office person (`quotes`) also has
 * Money -> Quotes, right after Money (the database's modules, then the app's one item under Money).
 * Slice 5.7: an admin or office person (`buy`) also has Parts -> To buy, right after Parts.
 */
function withQuotes(modules: string[]): string[] {
  return modules.flatMap((m) => (m === "Money" ? [m, "Quotes"] : m === "Parts" ? [m, "To buy"] : [m]));
}

/** The menu's words, in order. */
async function menuWords(page: Page): Promise<string[]> {
  return (await page.getByRole("navigation", { name: "Menu" }).getByRole("link").allInnerTexts()).map((t) => t.trim());
}

/** Turns an add-on on or off for Grand River, as our side (foundation_turn_module_on/_off). */
async function switchModule(code: string, on: boolean): Promise<void> {
  const fn = on ? "foundation_turn_module_on" : "foundation_turn_module_off";
  const r = await api(`/rest/v1/rpc/${fn}`, { method: "POST", key: "service", body: { client_id: GRAND_RIVER_ID, module: code } });
  if (r.status !== 200 && r.status !== 204) throw new Error(`${fn} ${code} failed: HTTP ${r.status} ${JSON.stringify(r.body)}`);
}

/** What foundation_my_modules() gives this person, in its order. */
async function myModuleRows(email: string): Promise<{ code: string; name: string; in_menu: boolean }[]> {
  const token = await tokenFor(email, testPassword());
  const r = await api("/rest/v1/rpc/foundation_my_modules", { method: "POST", bearer: token, body: {} });
  expect(r.status).toBe(200);
  return r.body as { code: string; name: string; in_menu: boolean }[];
}

/**
 * The module items this person's menu should show: the rows foundation_my_modules() marks in_menu,
 * in its order (Menu per person, foundation SPEC 2026-12-10). Checks that foundation IS on and not
 * in_menu (SPEC.md, Menu row, 2026-12-05: it gets no menu item), so the menu leaving it out is the
 * rule and not a missing row.
 */
async function myModules(email: string): Promise<string[]> {
  const rows = await myModuleRows(email);
  expect(rows.find((m) => m.code === "foundation")?.in_menu).toBe(false);
  return rows.filter((m) => m.in_menu).map((m) => m.name);
}

test("Dana's menu is Home, Setup, then exactly her business's modules from the database", async ({ page }) => {
  const modules = await myModules(PEOPLE.dana.email);
  expect(modules).toContain("Parts"); // inventory's shop-facing name (DECISIONS 2026-12-09)
  expect(modules).not.toContain("Reports"); // on, but not built yet: in no one's menu (2026-12-10)
  expect(modules).toContain("Ask"); // ai, built 2026-12-17 (ai/built 49038ac) and on for Grand River
  expect(modules).toContain("Manufacturing"); // built 2026-12-31 (slice 6.3) and on for Grand River
  expect(modules).toContain("Manuals"); // built 2027-01-01 (manuals f35a0b9) and on for both shops
  expect(modules).toContain("Stations"); // built 2027-01-01 (stations 760c67d) and on for Grand River
  expect(modules).toHaveLength(10); // six core + inventory + ai + manufacturing + manuals + stations (the seed), less foundation
  await signIn(page, PEOPLE.dana.email);
  await expect(page.getByTestId("business-name")).toHaveText(GRAND_RIVER);
  expect(await menuWords(page)).toEqual(["Home", "Setup", ...withQuotes(modules), "Settings"]);
  // Set up already (the seed): no "Finish setting up".
  await expect(page.getByTestId("home-setup")).toHaveCount(0);

  // A module item opens that module's page: Parts is inventory's list (slice (l)); a module with
  // no screens yet (Reports, opened by its address) says so; a module that is off has no page.
  await page.getByRole("navigation", { name: "Menu" }).getByRole("link", { name: "Parts" }).click();
  await expect(page.getByTestId("screen-parts")).toBeVisible();
  await page.goto("/m/reports");
  await expect(page.getByTestId("screen-module")).toBeVisible();
  await expect(page.getByRole("heading", { name: "Reports" })).toBeVisible();
  await expect(page.getByText("This part of HorseBenchSuite isn't built yet.")).toBeVisible();
  // Whichever add-on is off for Grand River right now, so the check doesn't depend on the seed's
  // add-ons (manufacturing was the example until slice 6.3 turned it on). If every add-on is on,
  // the test turns one off itself and back on after: it always checks a module that is off
  // (overseer, 2026-12-31: never a silent pass).
  const ADD_ONS = ["stations", "manuals", "manufacturing", "inventory", "ai"];
  const on = (await myModuleRows(PEOPLE.dana.email)).map((m) => m.code);
  const alreadyOff = ADD_ONS.find((c) => !on.includes(c));
  const off = alreadyOff ?? ADD_ONS[0];
  if (!alreadyOff) await switchModule(off, false);
  try {
    expect((await myModuleRows(PEOPLE.dana.email)).map((m) => m.code)).not.toContain(off);
    await page.goto(`/m/${off}`);
    await expect(page.getByTestId("screen-home")).toBeVisible();
  } finally {
    if (!alreadyOff) await switchModule(off, true);
  }
  await signOut(page);
});

test("Olive's menu has the core modules and Manuals only; Priya (not an admin) has no Setup item", async ({ page }) => {
  const olive = await myModules(PEOPLE.olive.email);
  expect(olive).toContain("Manuals"); // built 2027-01-01 (manuals f35a0b9); the seed turns it on for Other Shop
  expect(olive).toHaveLength(6); // the six core, less foundation, plus Manuals
  expect(olive).not.toContain("Parts");
  await signIn(page, PEOPLE.olive.email);
  await expect(page.getByTestId("business-name")).toHaveText(OTHER_SHOP);
  expect(await menuWords(page)).toEqual(["Home", "Setup", ...withQuotes(olive), "Settings"]);
  await signOut(page);

  await signIn(page, PEOPLE.priya.email);
  expect(await menuWords(page)).toEqual(["Home", ...withQuotes(await myModules(PEOPLE.priya.email)), "Settings"]);
  await signOut(page);
});

test("A tech's menu has no Money; the office keeps it; a money address tells a tech it's the office's", async ({ page }) => {
  const tom = await techModules(TOM);
  expect(tom).not.toContain("Money");
  await signIn(page, TOM);
  expect(await menuWords(page)).toEqual(["Home", ...tom]);
  // Opened directly: money's own page says who it's for, not an empty list.
  await page.goto("/m/money");
  await expect(page.getByTestId("screen-invoices")).toBeVisible();
  await expect(page.getByText(OFFICE_ONLY)).toBeVisible();
  await page.goto("/m/money/settings");
  await expect(page.getByText(OFFICE_ONLY)).toBeVisible();
  await signOut(page);

  await signIn(page, PEOPLE.priya.email);
  expect(await menuWords(page)).toContain("Money");
  await page.getByRole("navigation", { name: "Menu" }).getByRole("link", { name: "Money" }).click();
  await expect(page.getByTestId("screen-invoices")).toBeVisible();
  await expect(page.getByText(OFFICE_ONLY)).toHaveCount(0);
  await signOut(page);
});

test("Foundation has no menu item; the other items still come from foundation_my_modules()", async ({ page }) => {
  const rows = await myModuleRows(PEOPLE.dana.email);
  const foundation = rows.find((m) => m.code === "foundation");
  expect(foundation?.name).toBe("Foundation"); // on, by the seed
  await signIn(page, PEOPLE.dana.email);
  const words = await menuWords(page);
  expect(words).not.toContain("Foundation");
  expect(words).toEqual(["Home", "Setup", ...withQuotes(rows.filter((m) => m.in_menu).map((m) => m.name)), "Settings"]);
  // No page of its own either; Business details is reached from the Setup list.
  await page.goto("/m/foundation");
  await expect(page.getByTestId("screen-home")).toBeVisible();
  await page.getByRole("navigation", { name: "Menu" }).getByRole("link", { name: "Setup" }).click();
  await expect(page.getByTestId("setup-step-foundation").getByRole("button", { name: "Change Business details" })).toBeVisible();
  await signOut(page);
});

test("Setup and Business details need a signed-in admin", async ({ page }) => {
  // Signed out: both addresses go to Sign in.
  for (const path of ["/setup", "/setup/business-details", "/m/jobs"]) {
    await page.goto(path);
    await expect(page.getByTestId("screen-sign-in")).toBeVisible();
  }
  // Signed in, not an admin: plain words, no form.
  await signIn(page, PEOPLE.priya.email);
  await page.goto("/setup/business-details");
  await expect(page.getByTestId("screen-business-details")).toBeVisible();
  await expect(page.getByText(ADMIN_ONLY)).toBeVisible();
  await expect(page.getByLabel("Legal name")).toHaveCount(0);
  await page.goto("/setup");
  await expect(page.getByText(SETUP_ADMIN_ONLY)).toBeVisible();
  await signOut(page);
});

test("a business that isn't set up: its admin finishes Business details and the step is done", async ({ page }) => {
  // e2e.spec.ts turns Otto off ("a disabled person"); this test needs him on.
  const on = await api(`/rest/v1/users?id=eq.${PEOPLE.otto.id}`, { method: "PATCH", key: "service", body: { status: "active" } });
  expect(on.status).toBe(200);
  // Undo Other Shop's setup: with no legal name, the database empties setup_done_at.
  await setBusinessDetails(OTHER_SHOP_ID, { legal_name: null });
  try {
    // Otto (tech) is told to wait.
    await signIn(page, PEOPLE.otto.email);
    await expect(page.getByTestId("home-setup")).toHaveText(STILL_SETTING_UP);
    await signOut(page);

    // Olive (admin) is sent to the Setup list.
    await signIn(page, PEOPLE.olive.email);
    await page.getByRole("button", { name: "Finish setting up" }).click();
    await expect(page.getByTestId("screen-setup")).toBeVisible();
    const step = page.getByTestId("setup-step-foundation");
    await expect(step.getByTestId("setup-status-foundation")).toHaveText("Not done");
    await step.getByRole("button", { name: "Start Business details" }).click();

    await expect(page.getByTestId("screen-business-details")).toBeVisible();
    await expect(page.getByLabel("Street address")).toHaveValue(OTHER_SHOP_DETAILS.street);
    await page.getByLabel("Legal name").fill(OTHER_SHOP_DETAILS.legal_name);
    await page.getByRole("button", { name: "Save business details" }).click();

    // Saved: back on the Setup list, the step is done; Home no longer asks.
    await expect(page.getByTestId("screen-setup")).toBeVisible();
    await expect(page.getByTestId("setup-status-foundation")).toHaveText("Done");
    await expect(page.getByTestId("setup-step-foundation").getByRole("button", { name: "Change Business details" })).toBeVisible();
    await page.getByRole("navigation", { name: "Menu" }).getByRole("link", { name: "Home" }).click();
    await expect(page.getByTestId("home-setup")).toHaveCount(0);
    await signOut(page);
  } finally {
    await setBusinessDetails(OTHER_SHOP_ID, OTHER_SHOP_DETAILS);
  }
});

test.describe("touch", () => {
  test.use({ viewport: { width: 820, height: 1180 }, hasTouch: true, isMobile: true });

  test("the bottom bar shows 4 items and More; More opens the rest in the same order", async ({ page }) => {
    const modules = await myModules(PEOPLE.dana.email);
    const all = ["Home", "Setup", ...withQuotes(modules), "Settings"];
    await signIn(page, PEOPLE.dana.email);
    await expect(page.locator("[data-layout]")).toHaveAttribute("data-layout", "touch");
    const bar = page.getByRole("navigation", { name: "Menu" });
    expect((await bar.getByRole("link").allInnerTexts()).map((t) => t.trim())).toEqual(all.slice(0, 4));
    await bar.getByRole("button", { name: "More" }).click();
    await expect(page.getByTestId("menu-more")).toBeVisible();
    expect((await page.getByTestId("menu-more").getByRole("link").allInnerTexts()).map((t) => t.trim())).toEqual(all.slice(4));
    await page.getByTestId("menu-more").getByRole("link", { name: "Parts" }).click();
    await expect(page.getByTestId("screen-parts")).toBeVisible();
    await expect(page.getByTestId("menu-more")).toHaveCount(0);
  });

  test("a tech's bottom bar and More have no Money", async ({ page }) => {
    const all = ["Home", ...(await techModules(TOM))];
    await signIn(page, TOM);
    const bar = page.getByRole("navigation", { name: "Menu" });
    const onBar = (await bar.getByRole("link").allInnerTexts()).map((t) => t.trim());
    await bar.getByRole("button", { name: "More" }).click();
    const inMore = (await page.getByTestId("menu-more").getByRole("link").allInnerTexts()).map((t) => t.trim());
    expect([...onBar, ...inMore]).toEqual(all);
    expect([...onBar, ...inMore]).not.toContain("Money");
  });
});

test.describe("phone", () => {
  test.use({ viewport: { width: 390, height: 844 }, hasTouch: true, isMobile: true });

  test("the bottom bar and More have no Foundation item; the rest come from foundation_my_modules()", async ({ page }) => {
    const all = ["Home", "Setup", ...withQuotes(await myModules(PEOPLE.dana.email)), "Settings"];
    await signIn(page, PEOPLE.dana.email);
    await expect(page.locator("[data-layout]")).toHaveAttribute("data-layout", "touch");
    const bar = page.getByRole("navigation", { name: "Menu" });
    const onBar = (await bar.getByRole("link").allInnerTexts()).map((t) => t.trim());
    await bar.getByRole("button", { name: "More" }).click();
    const inMore = (await page.getByTestId("menu-more").getByRole("link").allInnerTexts()).map((t) => t.trim());
    expect([...onBar, ...inMore]).not.toContain("Foundation");
    expect(onBar).toEqual(all.slice(0, 4));
    expect(inMore).toEqual(all.slice(4));
  });

  test("a tech's phone menu has no Money", async ({ page }) => {
    const all = ["Home", ...(await techModules(TOM))];
    await signIn(page, TOM);
    const bar = page.getByRole("navigation", { name: "Menu" });
    const onBar = (await bar.getByRole("link").allInnerTexts()).map((t) => t.trim());
    await bar.getByRole("button", { name: "More" }).click();
    const inMore = (await page.getByTestId("menu-more").getByRole("link").allInnerTexts()).map((t) => t.trim());
    expect([...onBar, ...inMore]).toEqual(all);
  });
});
