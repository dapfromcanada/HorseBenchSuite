/**
 * Hosted and self-hosted sign-in (modules/foundation/SPEC.md, "Two modes" and the test row
 * "Hosted and self-hosted sign-in"), the not-active messages ("A business that isn't active is
 * locked out"), and the settings check that stops a hosted build with a database address.
 *
 * The hosted copy runs on 3000, the self-hosted copy on 3001 (playwright.config.ts). Locally the
 * directory and the database are the same stack, so the tests tell the two apart by WHICH calls
 * are made, and, for links, by giving one business a second name for the same server
 * (http://localhost:54321) in the directory.
 */
import { expect, test, type Page } from "@playwright/test";
import { execFileSync } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { appMode } from "../src/lib/app-mode";
import {
  clearMail,
  directoryWrite,
  HOSTED,
  linkFromMail,
  OTHER_SHOP,
  OTHER_SHOP_ID,
  PEOPLE,
  SELF_HOSTED,
  setBusinessStatus,
  stack,
  testPassword,
} from "./local";

test.describe.configure({ mode: "serial" });

const NOT_ACTIVE = "This business's account is not active. Contact HorseBenchSuite.";
const LOOKUP = "/rest/v1/rpc/directory_lookup";

/** Every request the page makes, in order, as "METHOD url". */
function watch(page: Page): string[] {
  const seen: string[] = [];
  page.on("request", (r) => seen.push(`${r.method()} ${r.url()}`));
  return seen;
}
const firstIndex = (seen: string[], part: string) => seen.findIndex((s) => s.includes(part));

async function signIn(page: Page, base: string, email: string) {
  await page.goto(`${base}/sign-in`);
  await expect(page.getByTestId("screen-sign-in")).toBeVisible();
  await page.getByLabel("Email").fill(email);
  await page.getByLabel("Password").fill(testPassword());
  await page.getByRole("button", { name: "Sign in" }).click();
}

// ------------------------------------------------------------------ hosted

test("hosted: sign-in asks the directory first, then signs in there; a reload asks again", async ({ page }) => {
  const seen = watch(page);
  const lookups: unknown[] = [];
  page.on("request", (r) => {
    if (r.url().includes(LOOKUP)) lookups.push(r.postDataJSON());
  });
  await signIn(page, HOSTED, PEOPLE.priya.email);
  await expect(page.getByTestId("screen-home")).toBeVisible();
  const lookup = firstIndex(seen, LOOKUP);
  const token = firstIndex(seen, "/auth/v1/token");
  expect(lookup).toBeGreaterThanOrEqual(0);
  expect(token).toBeGreaterThan(lookup);
  expect(lookups[0]).toEqual({ email: PEOPLE.priya.email });

  // Reload: no address is kept; the saved session's email is looked up again.
  seen.length = 0;
  await page.reload();
  await expect(page.getByTestId("screen-home")).toBeVisible();
  await expect(page.getByTestId("home-name")).toHaveText(PEOPLE.priya.name);
  expect(firstIndex(seen, LOOKUP)).toBeGreaterThanOrEqual(0);
  // Only the public key was used by the app: the service key never appears in a request.
  expect(seen.join("\n")).not.toContain(stack().SERVICE_ROLE_KEY);
  await page.getByRole("button", { name: "Sign out" }).click();
  await expect(page.getByTestId("screen-sign-in")).toBeVisible();
});

test("hosted: a reset link finds its database through the directory, not the link", async ({ page }) => {
  const local = stack().API_URL;
  const other = local.replace("127.0.0.1", "localhost");
  expect(other).not.toBe(local);
  // Other Shop "lives" at a second name for the same server, so we can see which address is used.
  await directoryWrite("set_address", { client_id: OTHER_SHOP_ID, api_url: other });
  try {
    await clearMail();
    const seen = watch(page);
    await page.goto(`${HOSTED}/forgot-password`);
    await page.getByLabel("Email").fill(PEOPLE.olive.email);
    await page.getByRole("button", { name: "Send reset link" }).click();
    await expect(page.getByText("If that email has an account, we sent a reset link.")).toBeVisible();
    expect(firstIndex(seen, LOOKUP)).toBeGreaterThanOrEqual(0);
    expect(firstIndex(seen, `${other}/auth/v1/recover`)).toBeGreaterThan(firstIndex(seen, LOOKUP));

    const link = await linkFromMail(PEOPLE.olive.email);
    expect(link).not.toContain("localhost"); // the link itself carries no database address
    seen.length = 0;
    await page.goto(link);
    await expect(page.getByTestId("screen-set-password")).toBeVisible();
    await expect(page.getByLabel("New password", { exact: true })).toBeVisible();
    await expect(page.getByTestId("business-name")).toHaveText(OTHER_SHOP);
    // The token went only to the address the directory gave for the email inside it.
    const lookupAt = firstIndex(seen, LOOKUP);
    expect(lookupAt).toBeGreaterThanOrEqual(0);
    expect(firstIndex(seen, `${other}/auth/v1/user`)).toBeGreaterThan(lookupAt);
    expect(seen.filter((s) => s.includes(`${local}/auth/v1/user`) || s.includes(`${local}/rest/v1/users`))).toEqual([]);
  } finally {
    await directoryWrite("set_address", { client_id: OTHER_SHOP_ID, api_url: local });
  }
});

test("hosted: a made-up link token is never trusted", async ({ page }) => {
  // A token claiming to be Olive's, not signed by any server: the directory is asked where
  // Olive's business lives, that database refuses the token, and the link reads as expired.
  const b64 = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
  const fake = `${b64({ alg: "HS256", typ: "JWT" })}.${b64({ email: PEOPLE.olive.email, role: "authenticated", exp: 4102444800 })}.bm90LXNpZ25lZA`;
  const seen = watch(page);
  await page.goto(`${HOSTED}/set-password?kind=reset#access_token=${fake}&refresh_token=x&expires_in=3600&token_type=bearer&type=recovery`);
  await expect(page.getByTestId("screen-set-password")).toBeVisible();
  await expect(page.getByTestId("error-message")).toHaveText("This link has expired. Ask for a new one.");
  expect(firstIndex(seen, LOOKUP)).toBeGreaterThanOrEqual(0);
});

test("hosted: a business the directory marks suspended stops at sign-in", async ({ page }) => {
  await directoryWrite("set_status", { client_id: OTHER_SHOP_ID, status: "suspended" });
  try {
    const seen = watch(page);
    await signIn(page, HOSTED, PEOPLE.olive.email);
    await expect(page.getByTestId("error-message")).toHaveText(NOT_ACTIVE);
    await expect(page.getByTestId("screen-sign-in")).toBeVisible();
    expect(firstIndex(seen, LOOKUP)).toBeGreaterThanOrEqual(0);
    expect(firstIndex(seen, "/auth/v1/token")).toBe(-1); // the password was never sent
  } finally {
    await directoryWrite("set_status", { client_id: OTHER_SHOP_ID, status: "active" });
  }
});

// ------------------------------------------------------------------ both modes: locked out at the wall

for (const [name, base] of [
  ["hosted", HOSTED],
  ["self-hosted", SELF_HOSTED],
] as const) {
  test(`${name}: a business suspended in its own database is signed out with the not-active message`, async ({ page }) => {
    await setBusinessStatus(OTHER_SHOP_ID, "suspended");
    try {
      await signIn(page, base, PEOPLE.olive.email);
      await expect(page.getByTestId("error-message")).toHaveText(NOT_ACTIVE);
      await expect(page.getByTestId("screen-sign-in")).toBeVisible();
      await expect(page.locator("body")).not.toContainText(OTHER_SHOP);
    } finally {
      await setBusinessStatus(OTHER_SHOP_ID, "active");
    }
    // Back to active: the same person gets in again.
    await signIn(page, base, PEOPLE.olive.email);
    await expect(page.getByTestId("screen-home")).toBeVisible();
    await expect(page.getByTestId("business-name")).toHaveText(OTHER_SHOP);
  });
}

// ------------------------------------------------------------------ self-hosted

test("self-hosted: signs in, reloads and resets straight to the database; never calls the directory", async ({ page }) => {
  const seen = watch(page);
  await signIn(page, SELF_HOSTED, PEOPLE.priya.email);
  await expect(page.getByTestId("screen-home")).toBeVisible();
  await page.reload();
  await expect(page.getByTestId("screen-home")).toBeVisible();
  await page.getByRole("button", { name: "Sign out" }).click();

  await clearMail();
  await page.goto(`${SELF_HOSTED}/forgot-password`);
  await page.getByLabel("Email").fill(PEOPLE.aaron.email);
  await page.getByRole("button", { name: "Send reset link" }).click();
  await expect(page.getByText("If that email has an account, we sent a reset link.")).toBeVisible();
  const link = await linkFromMail(PEOPLE.aaron.email);
  await page.goto(link);
  await expect(page.getByTestId("screen-set-password")).toBeVisible();
  await expect(page.getByLabel("New password", { exact: true })).toBeVisible();
  expect(page.url().startsWith(SELF_HOSTED)).toBe(true);

  expect(firstIndex(seen, "/auth/v1/token")).toBeGreaterThanOrEqual(0);
  expect(seen.filter((s) => s.includes("directory_lookup"))).toEqual([]);
});

// ------------------------------------------------------------------ the settings check

const b64 = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
// Made-up keys with the right shape; neither is a real key.
const FAKE_ANON = `${b64({ alg: "HS256" })}.${b64({ role: "anon" })}.c2ln`;
const FAKE_ADMIN = `${b64({ alg: "HS256" })}.${b64({ role: "service_role" })}.c2ln`;

test("settings: one pair only, a real address, and only a public key", () => {
  const dir = { VITE_DIRECTORY_URL: "https://dir.example", VITE_DIRECTORY_KEY: FAKE_ANON };
  const db = { VITE_SUPABASE_URL: "https://db.example", VITE_SUPABASE_ANON_KEY: FAKE_ANON };
  expect(appMode(dir)).toEqual({ kind: "hosted", directoryUrl: "https://dir.example", directoryKey: FAKE_ANON });
  expect(appMode(db)).toEqual({ kind: "self-hosted", url: "https://db.example", key: FAKE_ANON });
  expect(appMode({ ...dir, VITE_DIRECTORY_KEY: "sb_publishable_abc" }).kind).toBe("hosted");

  const broken = (env: Parameters<typeof appMode>[0]) => {
    const m = appMode(env);
    return m.kind === "broken" ? m.problem : `not broken: ${m.kind}`;
  };
  expect(broken({ ...dir, ...db })).toContain("A hosted build must have no database address");
  expect(broken({ ...dir, VITE_SUPABASE_URL: "https://db.example" })).toContain("Both");
  expect(broken({})).toContain("No connection settings");
  expect(broken({ VITE_DIRECTORY_URL: " ", VITE_DIRECTORY_KEY: "" })).toContain("No connection settings");
  expect(broken({ VITE_DIRECTORY_URL: "https://dir.example" })).toContain("VITE_DIRECTORY_KEY is empty");
  expect(broken({ VITE_SUPABASE_ANON_KEY: FAKE_ANON })).toContain("VITE_SUPABASE_URL is empty");
  expect(broken({ ...dir, VITE_DIRECTORY_URL: "ftp://dir.example" })).toContain("http:// or https://");
  expect(broken({ ...dir, VITE_DIRECTORY_KEY: FAKE_ADMIN })).toContain("must be the public key");
  expect(broken({ ...db, VITE_SUPABASE_ANON_KEY: "sb_secret_abc" })).toContain("must be the public key");
});

const WEB = resolve(dirname(fileURLToPath(import.meta.url)), "..");

/** Run a real `vite build` with only these settings. Returns the exit code and the output. */
function build(name: string, settings: Record<string, string>): { code: number; out: string } {
  const dir = test.info().outputPath(name);
  mkdirSync(dir, { recursive: true });
  writeFileSync(join(dir, ".env.local"), Object.entries(settings).map(([k, v]) => `${k}=${v}\n`).join(""));
  const env: NodeJS.ProcessEnv = { ...process.env, HBS_ENV_DIR: dir };
  for (const k of Object.keys(env)) if (k.startsWith("VITE_")) delete env[k];
  try {
    const out = execFileSync("npx", ["vite", "build", "--outDir", join(dir, "dist"), "--emptyOutDir", "--logLevel", "error"], {
      cwd: WEB,
      env,
      encoding: "utf8",
      shell: process.platform === "win32",
      stdio: ["ignore", "pipe", "pipe"],
      timeout: 180_000,
    });
    return { code: 0, out };
  } catch (e) {
    const err = e as { status?: number; stdout?: string; stderr?: string };
    return { code: err.status ?? 1, out: `${err.stdout ?? ""}${err.stderr ?? ""}` };
  }
}

test("settings: a build with both addresses, or neither, fails; each mode alone builds", async () => {
  test.setTimeout(600_000);
  const both = build("both", {
    VITE_DIRECTORY_URL: "http://127.0.0.1:59998",
    VITE_DIRECTORY_KEY: FAKE_ANON,
    VITE_SUPABASE_URL: "http://127.0.0.1:59999",
    VITE_SUPABASE_ANON_KEY: FAKE_ANON,
  });
  expect(both.code).not.toBe(0);
  expect(both.out).toContain("A hosted build must have no database address");

  const neither = build("neither", {});
  expect(neither.code).not.toBe(0);
  expect(neither.out).toContain("No connection settings");

  const admin = build("admin-key", { VITE_DIRECTORY_URL: "http://127.0.0.1:59998", VITE_DIRECTORY_KEY: FAKE_ADMIN });
  expect(admin.code).not.toBe(0);
  expect(admin.out).toContain("must be the public key");

  expect(build("hosted", { VITE_DIRECTORY_URL: "http://127.0.0.1:59998", VITE_DIRECTORY_KEY: FAKE_ANON }).code).toBe(0);
  expect(build("self-hosted", { VITE_SUPABASE_URL: "http://127.0.0.1:59999", VITE_SUPABASE_ANON_KEY: FAKE_ANON }).code).toBe(0);
});
