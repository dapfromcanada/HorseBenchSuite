/**
 * Test helpers for the LOCAL Supabase stack. Keys are read from `npx supabase status` at run
 * time and held in memory only; the test password comes from HBS_TEST_PASSWORD (the
 * environment or the repo's .env, gitignored). Anything not on 127.0.0.1 or localhost is refused.
 */
import { execFileSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { testPorts } from "./ports";

export const REPO = resolve(dirname(fileURLToPath(import.meta.url)), "..", "..", "..");
/**
 * The mail catcher and the two test copies of the app (playwright.config.ts): hosted on 3000,
 * self-hosted on 3001, mail on 54324; a test slot moves them (tests/ports.ts).
 */
const PORTS = testPorts();
export const MAILPIT = PORTS.mailpit;
export const HOSTED = PORTS.hosted;
export const SELF_HOSTED = PORTS.selfHosted;

export const PEOPLE = {
  dana: { email: "dana.whitfield@grandriver.test", name: "Dana Whitfield", role: "Admin" },
  priya: { email: "priya.raman@grandriver.test", name: "Priya Raman", role: "Office" },
  marcus: { email: "marcus.bell@grandriver.test", name: "Marcus Bell", role: "Tech" },
  aaron: { email: "aaron.little@grandriver.test", name: "Aaron Little", role: "Tech" },
  olive: { email: "olive.other@othershop.test", name: "Olive Other", role: "Admin" },
  otto: { id: "d2000000-0000-4000-8000-000000000002", email: "otto.other@othershop.test", name: "Otto Other", role: "Tech" },
} as const;

export const GRAND_RIVER = "Grand River Machine & Repair";
export const OTHER_SHOP = "Other Shop";
export const GRAND_RIVER_ID = "d1000000-0000-4000-8000-000000000000";
export const OTHER_SHOP_ID = "d2000000-0000-4000-8000-000000000000";

function requireLocal(url: string): void {
  const host = new URL(url).hostname;
  if (host !== "127.0.0.1" && host !== "localhost") {
    throw new Error(`refusing a non-local address: ${url}`);
  }
}

type Status = { API_URL: string; ANON_KEY: string; SERVICE_ROLE_KEY: string };
let cached: Status | null = null;

export function stack(): Status {
  if (cached) return cached;
  const raw = execFileSync("npx", ["supabase", "status", "-o", "json"], {
    cwd: REPO,
    encoding: "utf8",
    shell: process.platform === "win32",
    stdio: ["ignore", "pipe", "ignore"],
  });
  const s = JSON.parse(raw.slice(raw.indexOf("{"))) as Status;
  requireLocal(s.API_URL);
  cached = s;
  return s;
}

export function testPassword(): string {
  let pw = process.env.HBS_TEST_PASSWORD;
  const envFile = resolve(REPO, ".env");
  if (!pw && existsSync(envFile)) {
    const line = readFileSync(envFile, "utf8").split(/\r?\n/).find((l) => l.startsWith("HBS_TEST_PASSWORD="));
    pw = line?.slice("HBS_TEST_PASSWORD=".length).trim();
  }
  if (!pw) throw new Error("HBS_TEST_PASSWORD is not set (copy .env.example to .env at the repo root)");
  return pw;
}

export async function api(
  path: string,
  init: { method?: string; key?: "anon" | "service"; bearer?: string; body?: unknown } = {},
): Promise<{ status: number; body: unknown }> {
  const s = stack();
  const key = init.key === "service" ? s.SERVICE_ROLE_KEY : s.ANON_KEY;
  const res = await fetch(`${s.API_URL}${path}`, {
    method: init.method ?? "GET",
    headers: {
      apikey: key,
      Authorization: `Bearer ${init.bearer ?? key}`,
      "Content-Type": "application/json",
      Prefer: "return=representation",
    },
    body: init.body === undefined ? undefined : JSON.stringify(init.body),
  });
  const text = await res.text();
  let body: unknown = text;
  try {
    body = text ? JSON.parse(text) : null;
  } catch {
    // not JSON
  }
  return { status: res.status, body };
}

/** Sign in through the API, the way the app does. Returns the access token. */
export async function tokenFor(email: string, password: string): Promise<string> {
  const r = await api("/auth/v1/token?grant_type=password", { method: "POST", body: { email, password } });
  const token = (r.body as { access_token?: string } | null)?.access_token;
  if (r.status !== 200 || !token) throw new Error(`sign-in for ${email} failed: HTTP ${r.status}`);
  return token;
}

/** A one-time reset link, made with the admin API (our side), landing on Set password. */
export async function recoveryLink(email: string): Promise<string> {
  const r = await api("/auth/v1/admin/generate_link", {
    method: "POST",
    key: "service",
    body: { type: "recovery", email, redirect_to: `${HOSTED}/set-password?kind=reset` },
  });
  const link = (r.body as { action_link?: string } | null)?.action_link;
  if (r.status !== 200 || !link) throw new Error(`generate_link failed: HTTP ${r.status}`);
  requireLocal(link);
  return link;
}

// ------------------------------------------------------------------ mail catcher (Mailpit)

export async function clearMail(): Promise<void> {
  await fetch(`${MAILPIT}/api/v1/messages`, { method: "DELETE" });
}

/** Wait for the newest email to `to` and return the first Supabase Auth link in it. */
export async function linkFromMail(to: string, timeoutMs = 20_000): Promise<string> {
  const until = Date.now() + timeoutMs;
  while (Date.now() < until) {
    const res = await fetch(`${MAILPIT}/api/v1/search?query=${encodeURIComponent(`to:"${to}"`)}`);
    const found = (await res.json()) as { messages?: { ID: string }[] };
    const id = found.messages?.[0]?.ID;
    if (id) {
      const msg = (await (await fetch(`${MAILPIT}/api/v1/message/${id}`)).json()) as { HTML?: string; Text?: string };
      const text = `${msg.HTML ?? ""}\n${msg.Text ?? ""}`.replaceAll("&amp;", "&");
      const m = /https?:\/\/[^\s"'<>]+\/auth\/v1\/verify\?[^\s"'<>]+/.exec(text);
      if (m) {
        requireLocal(m[0]);
        return m[0];
      }
    }
    await new Promise((r) => setTimeout(r, 500));
  }
  throw new Error(`no email with a link reached ${to} in ${timeoutMs} ms`);
}

/** One write to the local directory, as our side (backoffice_directory_write, service key). */
export async function directoryWrite(action: string, args: Record<string, unknown>): Promise<void> {
  const r = await api("/rest/v1/rpc/backoffice_directory_write", { method: "POST", key: "service", body: { action, args } });
  if (r.status !== 200) throw new Error(`directory ${action} failed: HTTP ${r.status} ${JSON.stringify(r.body)}`);
}

/** A business's status in its own database (foundation's clients.status), as our side. */
export async function setBusinessStatus(clientId: string, status: "active" | "suspended" | "closed"): Promise<void> {
  const r = await api(`/rest/v1/clients?id=eq.${clientId}`, { method: "PATCH", key: "service", body: { status } });
  if (r.status !== 200) throw new Error(`setting ${clientId} ${status} failed: HTTP ${r.status}`);
}

/**
 * A business's "Quotes required" (money_settings.quotes_required, slice 5.5), as our side. On by
 * default; a test that still clicks "Add job" turns it off in its own setup and back on after
 * (approved by the overseer, 2026-12-21).
 */
export async function setQuotesRequired(clientId: string, on: boolean): Promise<void> {
  const r = await api(`/rest/v1/money_settings?client_id=eq.${clientId}`, {
    method: "PATCH",
    key: "service",
    body: { quotes_required: on },
  });
  if (r.status !== 200 || (r.body as unknown[]).length !== 1) {
    throw new Error(`setting ${clientId} quotes_required ${on} failed: HTTP ${r.status}`);
  }
}

/** Other Shop's business details as the seed has them (supabase/seed/seed.sql). */
export const OTHER_SHOP_DETAILS = {
  legal_name: "Other Shop Inc.",
  street: "8 Sample Ave",
  city: "Red Deer",
  province: "AB",
  postal_code: "T4N 0A1",
  phone: "403-555-0199",
  tax_number: "987654321RT0001",
  tax_registered: true,
};

/** Change a business's details as our side (service key). Clearing a required one undoes setup. */
export async function setBusinessDetails(clientId: string, details: Record<string, unknown>): Promise<void> {
  const r = await api(`/rest/v1/clients?id=eq.${clientId}`, { method: "PATCH", key: "service", body: details });
  if (r.status !== 200) throw new Error(`changing ${clientId} details failed: HTTP ${r.status} ${JSON.stringify(r.body)}`);
}
/** Reset the database (migrations + seed), set the test passwords and write the local directory rows. */
/**
 * A fresh database with the seed and the test passwords. `photoFiles` also puts a file in
 * storage for each seeded job photo (for the screens); the closing reset leaves them out, so the
 * database ends as a plain `supabase db reset` leaves it (pgTAP counts files in an empty bucket).
 */
export function resetDatabase({ photoFiles = true }: { photoFiles?: boolean } = {}): void {
  execFileSync("npx", ["supabase", "db", "reset"], {
    cwd: REPO,
    shell: process.platform === "win32",
    stdio: ["ignore", "ignore", "inherit"],
    timeout: 300_000,
  });
  cached = null;
  // Auth restarts with the reset; try a few times while it comes back.
  for (let i = 0; ; i++) {
    try {
      execFileSync("python", ["tools/set_test_passwords.py", "--json"], { cwd: REPO, stdio: "ignore", timeout: 120_000 });
      // Hosted sign-in needs the directory rows; they hold the local public key, so they are
      // written here, never in the seed or Git (finding #36).
      execFileSync("python", ["tools/set_local_directory.py", "--json"], { cwd: REPO, stdio: "ignore", timeout: 120_000 });
      // The seeded field-work photos need files in storage (jobs, 2026-12-07).
      if (photoFiles) execFileSync("python", ["tools/seed_photo_files.py", "--json"], { cwd: REPO, stdio: "ignore", timeout: 120_000 });
      return;
    } catch (e) {
      if (i >= 9) throw e;
      execFileSync(process.execPath, ["-e", "setTimeout(() => {}, 3000)"]);
    }
  }
}
