import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { appMode, cleanAddress, isPublicKey, type ModeEnv } from "./app-mode";
import { arrivedWith } from "./link";

/**
 * The connection to the business's database (modules/foundation/SPEC.md, "The directory").
 *
 * Self-hosted: one connection, straight to the address in the settings. The directory is never
 * called.
 *
 * Hosted: the settings hold only the directory's address. Every connection's address and key
 * come from directory_lookup(email); the app keeps NO address of its own. Where the email comes
 * from:
 *   - Sign in and Forgot password: the email the person typed.
 *   - Reload: the email in the saved session (localStorage "hbs-auth"); a fresh lookup each time,
 *     so a moved or suspended business is noticed and a tampered saved address can't exist.
 *   - An invite or reset link: the email inside the link's token (src/lib/link.ts). The token is
 *     sent only to the address the directory gives for that email.
 * After any session appears, session.tsx also checks its email is the one we looked up.
 *
 * Only public keys are ever used here (checked: isPublicKey). The service key never goes in the
 * web app.
 */

export const mode = appMode(import.meta.env as ModeEnv);

export const NOT_ACTIVE_MESSAGE = "This business's account is not active. Contact HorseBenchSuite.";
export const CANT_REACH_MESSAGE = "We can't reach the server. Check your connection and try again.";

/** Where supabase-js saves the session. Fixed, so a reload can read the email before connecting. */
export const STORAGE_KEY = "hbs-auth";

export type Lookup = { apiUrl: string; publicKey: string; status: string };

export class LookupError extends Error {
  constructor(readonly code: string) {
    super(code);
  }
}

/** A business with any status but `active` (suspended, closed, moving) stops at sign-in. */
export function isActive(status: string): boolean {
  return status === "active";
}

function keyHeaders(key: string): Record<string, string> {
  // A JWT anon key also goes as the bearer; an sb_publishable_ key goes as apikey only.
  return key.startsWith("sb_publishable_") ? { apikey: key } : { apikey: key, Authorization: `Bearer ${key}` };
}

/** Ask the directory where this email's business lives. Hosted mode only. */
export async function directoryLookup(email: string): Promise<Lookup> {
  if (mode.kind !== "hosted") throw new LookupError("LOOKUP-NOT-HOSTED");
  let res: Response;
  try {
    res = await fetch(`${mode.directoryUrl}/rest/v1/rpc/directory_lookup`, {
      method: "POST",
      headers: { ...keyHeaders(mode.directoryKey), "Content-Type": "application/json" },
      body: JSON.stringify({ email: email.trim().toLowerCase() }),
    });
  } catch {
    throw new LookupError("LOOKUP-NETWORK");
  }
  if (!res.ok) throw new LookupError(`LOOKUP-${res.status}`);
  let rows: unknown;
  try {
    rows = await res.json();
  } catch {
    throw new LookupError("LOOKUP-BAD-ANSWER");
  }
  const row = (Array.isArray(rows) ? rows[0] : null) as { api_url?: unknown; public_key?: unknown; status?: unknown } | null;
  const apiUrl = typeof row?.api_url === "string" ? cleanAddress(row.api_url) : null;
  const publicKey = typeof row?.public_key === "string" ? row.public_key : "";
  // Never connect with anything but a public key, whatever the answer says.
  if (!apiUrl || !isPublicKey(publicKey) || typeof row?.status !== "string") {
    throw new LookupError("LOOKUP-BAD-ANSWER");
  }
  return { apiUrl, publicKey, status: row.status };
}

// ------------------------------------------------------------------ the current connection

type Connection = { client: SupabaseClient; url: string; key: string; email: string | null };

let connection: Connection | null = null;
const listeners = new Set<(client: SupabaseClient | null) => void>();

export function currentClient(): SupabaseClient | null {
  return connection?.client ?? null;
}

/** Hosted: the email the current connection was looked up for (lower case). Self-hosted: null. */
export function connectedEmail(): string | null {
  return connection?.email ?? null;
}

/** Told (synchronously) whenever the app switches to another database. */
export function onClientChange(cb: (client: SupabaseClient | null) => void): () => void {
  listeners.add(cb);
  return () => listeners.delete(cb);
}

export function connect(url: string, key: string, email: string | null): SupabaseClient {
  const who = email ? email.trim().toLowerCase() : null;
  if (connection && connection.url === url && connection.key === key) {
    connection.email = who;
    return connection.client;
  }
  connection?.client.auth.stopAutoRefresh();
  const client = createClient(url, key, {
    auth: {
      // Invite and reset links come back with the session in the address (#access_token=...).
      flowType: "implicit",
      detectSessionInUrl: true,
      persistSession: true,
      autoRefreshToken: true,
      storageKey: STORAGE_KEY,
    },
  });
  connection = { client, url, key, email: who };
  listeners.forEach((cb) => cb(client));
  return client;
}

/** Hosted: look the email up and connect to its business. Stops on a business that isn't active. */
export async function connectFor(email: string): Promise<{ client: SupabaseClient } | { stopped: "not-active" }> {
  const found = await directoryLookup(email);
  if (!isActive(found.status)) return { stopped: "not-active" };
  return { client: connect(found.apiUrl, found.publicKey, email) };
}

/** Forget the saved session without asking any server (used when we don't trust the address). */
export function forgetSavedSession(): void {
  try {
    window.localStorage.removeItem(STORAGE_KEY);
  } catch {
    // storage unavailable: nothing saved
  }
}

function savedSessionEmail(): string | null {
  try {
    const raw = window.localStorage.getItem(STORAGE_KEY);
    const email = raw ? (JSON.parse(raw) as { user?: { email?: unknown } }).user?.email : null;
    return typeof email === "string" && email.includes("@") ? email.trim().toLowerCase() : null;
  } catch {
    return null;
  }
}

/**
 * The session supabase-js saved in this browser, read without any server (for opening the app
 * with no signal: who was signed in here). Never trusted for anything the database decides.
 */
export function savedSessionUserId(): string | null {
  try {
    const raw = window.localStorage.getItem(STORAGE_KEY);
    const id = raw ? (JSON.parse(raw) as { user?: { id?: unknown } }).user?.id : null;
    return typeof id === "string" && id ? id : null;
  } catch {
    return null;
  }
}

let started: Promise<{ notice: string | null }> | null = null;

/** Start again from scratch (the signal came back after an offline start). */
export function restartConnection(): Promise<{ notice: string | null }> {
  started = null;
  return startConnection();
}

/**
 * Called once at start-up. Self-hosted: connect to the settings' address. Hosted: if a link or a
 * saved session names an email, look it up and connect; otherwise stay unconnected until Sign in.
 */
export function startConnection(): Promise<{ notice: string | null }> {
  started ??= (async () => {
    if (mode.kind === "broken") return { notice: null };
    if (mode.kind === "self-hosted") {
      connect(mode.url, mode.key, null);
      return { notice: null };
    }
    const email = arrivedWith.tokenEmail ?? savedSessionEmail();
    if (!email) return { notice: null };
    try {
      const r = await connectFor(email);
      if ("stopped" in r) {
        forgetSavedSession();
        return { notice: NOT_ACTIVE_MESSAGE };
      }
      return { notice: null };
    } catch {
      return { notice: CANT_REACH_MESSAGE };
    }
  })();
  return started;
}
