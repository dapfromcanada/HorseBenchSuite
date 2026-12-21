/**
 * The shell's screen tests for two of Derek's 2026-12-10 decisions:
 * - "Menu on screen" (modules/foundation/SPEC.md, Menu per person): the menu comes only from
 *   foundation_my_modules()'s in_menu. Dana, an admin, unticks Scheduling on Tom's Person page
 *   (people's Menu tab), so his menu has no
 *   Scheduling, but his schedule still opens from a link (the menu is tidiness, not a lock). Back
 *   to role defaults, it returns. Reports, not built yet, is in no one's menu.
 * - "Prices on screen" (modules/inventory/SPEC.md, Part prices and techs): as Tom with "Techs can
 *   see part prices" off, there's no price on Parts, Part or the tablet's Parts tab. On, the
 *   Parts list and Part page show prices (never cost). The tablet's Parts tab never shows a price.
 * Each test puts the seed back in `finally`, so the other tests see it as it was.
 */
import { expect, test, type Page } from "@playwright/test";
import { api, PEOPLE, testPassword, tokenFor } from "./local";

test.describe.configure({ mode: "serial" });

const TOM = "tom.kowalczyk@grandriver.test";
const TOM_ID = "d1000000-0000-4000-8000-000000000005";
const GRAND_RIVER = "d1000000-0000-4000-8000-000000000000";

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

/** Every word in the menu (side menu, or bottom bar plus More), in order. */
async function allMenuWords(page: Page): Promise<string[]> {
  const nav = page.getByRole("navigation", { name: "Menu" });
  const words = (await nav.getByRole("link").allInnerTexts()).map((t) => t.trim());
  const more = nav.getByRole("button", { name: "More" });
  if (await more.count()) {
    await more.click();
    words.push(...(await page.getByTestId("menu-more").getByRole("link").allInnerTexts()).map((t) => t.trim()));
    await page.keyboard.press("Escape");
  }
  return words;
}

/** Calls a database function as a person, and expects it to work. */
async function rpcAs(email: string, fn: string, body: Record<string, unknown>): Promise<unknown> {
  const token = await tokenFor(email, testPassword());
  const r = await api(`/rest/v1/rpc/${fn}`, { method: "POST", bearer: token, body });
  expect(r.status, `${fn}: ${JSON.stringify(r.body)}`).toBeLessThan(300);
  return r.body;
}

/** foundation_my_modules() for this person: the names in_menu marks, in order. */
async function inMenu(email: string): Promise<{ code: string; name: string; in_menu: boolean }[]> {
  return (await rpcAs(email, "foundation_my_modules", {})) as { code: string; name: string; in_menu: boolean }[];
}

// ------------------------------------------------------------------------------- Menu on screen

/** As an admin: Tom's Person page, Menu tab (people's screen, foundation's functions). */
async function openTomsMenu(page: Page) {
  await page.goto(`/m/people/person/${TOM_ID}`);
  await page.getByRole("tab", { name: "Menu" }).click();
  await expect(page.getByTestId("person-menu").getByTestId("menu-row").first()).toBeVisible();
}

test("Menu on screen: an admin hides Scheduling for Tom; his schedule still opens; back to defaults brings it back", async ({ page }) => {
  const before = await inMenu(TOM);
  expect(before.find((m) => m.code === "scheduling")?.in_menu).toBe(true);
  try {
    // Dana, on Tom's Person page, Menu tab (people's screen): untick Scheduling. Saved at once.
    await signIn(page, PEOPLE.dana.email);
    await openTomsMenu(page);
    const box = page.getByTestId("person-menu").getByRole("checkbox", { name: "Scheduling" });
    await expect(box).toBeChecked();
    await box.uncheck();
    await expect(box).not.toBeChecked();
    await expect(box).toBeEnabled(); // the save and reload are done
    await expect.poll(async () => (await inMenu(TOM)).find((m) => m.code === "scheduling")?.in_menu).toBe(false);
    await signOut(page);
    const hidden = await inMenu(TOM);

    await signIn(page, TOM);
    const words = await allMenuWords(page);
    expect(words).toEqual(["Home", ...hidden.filter((m) => m.in_menu).map((m) => m.name)]);
    expect(words).not.toContain("Scheduling");
    // Tidiness, not a lock: the schedule still opens from a link, with his visit on it.
    await page.goto("/m/scheduling");
    await expect(page.getByRole("heading", { name: "My schedule" })).toBeVisible();
    await expect(page.getByText("Job 1354")).toBeVisible();
    await signOut(page);

    // Dana: "Back to role defaults" on the same tab.
    await signIn(page, PEOPLE.dana.email);
    await openTomsMenu(page);
    await page.getByTestId("person-menu").getByRole("button", { name: "Back to role defaults" }).click();
    await expect(page.getByTestId("person-menu").getByRole("checkbox", { name: "Scheduling" })).toBeChecked();
    await expect.poll(async () => (await inMenu(TOM)).find((m) => m.code === "scheduling")?.in_menu).toBe(true);
    await signOut(page);

    await signIn(page, TOM);
    expect(await allMenuWords(page)).toContain("Scheduling");
    await signOut(page);
  } finally {
    // Clean-up only, through the same function the button calls.
    await rpcAs(PEOPLE.dana.email, "foundation_reset_person_menu", { user_id: TOM_ID });
  }
  expect(await inMenu(TOM)).toEqual(before);
});

test("Menu on screen: Reports, not built yet, is in no one's menu, but its page still says so", async ({ page }) => {
  for (const email of [PEOPLE.dana.email, PEOPLE.priya.email, TOM, PEOPLE.olive.email]) {
    const rows = await inMenu(email);
    expect(rows.filter((m) => m.code === "reports" && m.in_menu)).toEqual([]);
    await signIn(page, email);
    expect(await allMenuWords(page)).not.toContain("Reports");
    await signOut(page);
  }
  await signIn(page, PEOPLE.dana.email);
  await page.goto("/m/reports");
  await expect(page.getByTestId("screen-module")).toBeVisible();
  await expect(page.getByText("This part of HorseBenchSuite isn't built yet.")).toBeVisible();
  await signOut(page);
});

// ---------------------------------------------------------------------------- Prices on screen

async function setPrices(see: boolean) {
  expect(await rpcAs(PEOPLE.dana.email, "inventory_set_techs_see_prices", { see })).toBe(see);
}

async function partId(number: string): Promise<string> {
  const r = await api(
    `/rest/v1/inventory_items?select=id&client_id=eq.${GRAND_RIVER}&part_number=eq.${encodeURIComponent(number)}`,
    { key: "service" },
  );
  const rows = r.body as { id: string }[];
  expect(rows).toHaveLength(1);
  return rows[0]!.id;
}

/** The Parts list and a Part page as Tom: whether prices show. Cost never does. */
async function checkPartsScreens(page: Page, pricesShown: boolean) {
  await page.goto("/m/inventory");
  await expect(page.getByTestId("screen-parts")).toBeVisible();
  await expect(page.getByRole("cell", { name: "BRG-6204" })).toBeVisible();
  await expect(page.getByRole("columnheader", { name: "Price ($)" })).toHaveCount(pricesShown ? 1 : 0);
  const row = page.getByRole("row").filter({ hasText: "BRG-6204" });
  if (pricesShown) await expect(row).toContainText("12.95");
  else {
    await expect(row).not.toContainText("12.95");
    expect(await page.getByTestId("screen-parts").innerText()).not.toContain("$");
  }

  await page.goto(`/m/inventory/part/${await partId("BRG-6204")}`);
  const part = page.getByTestId("screen-part");
  await expect(part.getByRole("heading", { name: "BRG-6204" })).toBeVisible();
  await expect(part.getByText("Price", { exact: true })).toHaveCount(pricesShown ? 1 : 0);
  // On, the price may show in more than one place (the Price fact, and history); off, nowhere.
  if (pricesShown) await expect(part.getByText("$12.95").first()).toBeVisible();
  else await expect(part.getByText("$12.95")).toHaveCount(0);
  await expect(part.getByText("Cost", { exact: true })).toHaveCount(0);
  if (!pricesShown) expect(await part.innerText()).not.toContain("$");
}

test("Prices on screen: Tom sees no prices with the switch off, and prices but never cost with it on", async ({ page }) => {
  await setPrices(false);
  try {
    await signIn(page, TOM);
    await checkPartsScreens(page, false);
    await signOut(page);

    await setPrices(true);
    await signIn(page, TOM);
    await checkPartsScreens(page, true);
    await signOut(page);
  } finally {
    await setPrices(false);
  }
});

test.describe("tablet", () => {
  test.use({ viewport: { width: 820, height: 1180 }, hasTouch: true, isMobile: true });

  async function jobId(number: number): Promise<string> {
    const r = await api(`/rest/v1/jobs?select=id,status&client_id=eq.${GRAND_RIVER}&number=eq.${number}`, { key: "service" });
    const rows = r.body as { id: string; status: string }[];
    expect(rows).toHaveLength(1);
    return rows[0]!.id;
  }

  async function recallIfOut(id: string) {
    const s = await api(`/rest/v1/jobs?select=status&id=eq.${id}`, { key: "service" });
    if ((s.body as { status: string }[])[0]?.status !== "checked_out") return;
    await rpcAs(PEOPLE.priya.email, "scheduling_recall", { job_id: id, reason: "Playwright clean-up" });
  }

  test("Prices on screen: the tablet's Parts tab shows no price, switch off or on", async ({ page }) => {
    const id = await jobId(1354);
    try {
      for (const see of [false, true]) {
        await setPrices(see);
        await signIn(page, TOM);
        await page.goto("/m/jobs/tablet");
        await expect(page.getByTestId("screen-my-jobs")).toBeVisible();
        await page.getByTestId("scheduled-job-card").filter({ hasText: "1354" }).getByRole("button", { name: "Take out" }).click();
        await expect(page.getByTestId("screen-tablet-job")).toBeVisible();
        await page.getByRole("tab", { name: "Parts", exact: true }).click();
        const tab = page.getByTestId("tablet-parts");
        await expect(page.getByTestId("tablet-part-add").getByLabel("Part")).toBeVisible();
        expect(await tab.innerText(), `switch ${see ? "on" : "off"}`).not.toContain("$");
        expect(await tab.innerText()).not.toMatch(/\bPrice\b|\bCost\b/);
        await recallIfOut(id);
        // The tablet learns of the recall at its next sync; until then sign-out is refused ("1 job
        // is still out on this tablet", foundation's 5.5 run, slot 3). Wait until it shows the recall.
        await page.goto("/m/jobs/tablet");
        await expect(page.getByText(/Recalled by the office/).first()).toBeVisible({ timeout: 20_000 });
        await signOut(page);
      }
    } finally {
      await recallIfOut(id);
      await setPrices(false);
    }
  });
});
