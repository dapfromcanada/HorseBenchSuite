/**
 * Which way this copy of the app connects (modules/foundation/SPEC.md, "Two modes").
 *
 *   Hosted:      VITE_DIRECTORY_URL + VITE_DIRECTORY_KEY, and NO database address.
 *                Sign-in and "Forgot password?" ask directory_lookup(email) where the business
 *                lives, then connect there.
 *   Self-hosted: VITE_SUPABASE_URL + VITE_SUPABASE_ANON_KEY. Connect straight there; the
 *                directory is never called.
 *
 * Both set, neither set, half a pair, a bad address or a key that isn't the PUBLIC key: the
 * settings are broken. vite.config.ts runs this same check and refuses to build or start, so a
 * hosted build can never carry a database address (spec Done-when).
 *
 * No imports: vite.config.ts and the Playwright checks load this file too.
 */

export type AppMode =
  | { kind: "hosted"; directoryUrl: string; directoryKey: string }
  | { kind: "self-hosted"; url: string; key: string }
  | { kind: "broken"; problem: string };

export type ModeEnv = {
  VITE_SUPABASE_URL?: string;
  VITE_SUPABASE_ANON_KEY?: string;
  VITE_DIRECTORY_URL?: string;
  VITE_DIRECTORY_KEY?: string;
};

function clean(v: unknown): string {
  return typeof v === "string" ? v.trim() : "";
}

function decodeBase64Url(part: string): string {
  const b64 = part.replace(/-/g, "+").replace(/_/g, "/");
  const padded = b64 + "=".repeat((4 - (b64.length % 4)) % 4);
  return atob(padded);
}

/** The payload of a JWT, unchecked (no signature check: only for reading a claim). */
export function jwtPayload(token: string): Record<string, unknown> | null {
  const parts = token.split(".");
  if (parts.length !== 3 || !parts[1]) return null;
  try {
    const value: unknown = JSON.parse(decodeBase64Url(parts[1] ?? ""));
    return value && typeof value === "object" ? (value as Record<string, unknown>) : null;
  } catch {
    return null;
  }
}

/**
 * True only for a PUBLIC key: an `sb_publishable_` key, or a JWT whose role is `anon`. The same
 * rule the directory uses (backoffice `check_public_key`). Admin and secret keys never pass.
 */
export function isPublicKey(key: string): boolean {
  if (key.startsWith("sb_publishable_")) return true;
  return jwtPayload(key)?.role === "anon";
}

/** An http(s) address with nothing after the host but an optional path; trailing slash removed. */
export function cleanAddress(value: string): string | null {
  let u: URL;
  try {
    u = new URL(value);
  } catch {
    return null;
  }
  if (u.protocol !== "http:" && u.protocol !== "https:") return null;
  if (u.username || u.password || u.search || u.hash) return null;
  return `${u.origin}${u.pathname}`.replace(/\/+$/, "");
}

export function appMode(env: ModeEnv): AppMode {
  const db = clean(env.VITE_SUPABASE_URL);
  const dbKey = clean(env.VITE_SUPABASE_ANON_KEY);
  const dir = clean(env.VITE_DIRECTORY_URL);
  const dirKey = clean(env.VITE_DIRECTORY_KEY);
  const hasDb = Boolean(db || dbKey);
  const hasDir = Boolean(dir || dirKey);

  if (hasDb && hasDir) {
    return {
      kind: "broken",
      problem:
        "Both a database address (VITE_SUPABASE_URL) and a directory address (VITE_DIRECTORY_URL) are set. " +
        "Set only one: the directory for a hosted copy, the database for a self-hosted copy. " +
        "A hosted build must have no database address.",
    };
  }
  if (!hasDb && !hasDir) {
    return {
      kind: "broken",
      problem:
        "No connection settings. Set VITE_DIRECTORY_URL and VITE_DIRECTORY_KEY (hosted), " +
        "or VITE_SUPABASE_URL and VITE_SUPABASE_ANON_KEY (self-hosted).",
    };
  }

  const [address, key, addressName, keyName] = hasDir
    ? [dir, dirKey, "VITE_DIRECTORY_URL", "VITE_DIRECTORY_KEY"]
    : [db, dbKey, "VITE_SUPABASE_URL", "VITE_SUPABASE_ANON_KEY"];
  if (!address) return { kind: "broken", problem: `${keyName} is set but ${addressName} is empty.` };
  if (!key) return { kind: "broken", problem: `${addressName} is set but ${keyName} is empty.` };
  const url = cleanAddress(address);
  if (!url) return { kind: "broken", problem: `${addressName} must be an http:// or https:// address.` };
  if (!isPublicKey(key)) {
    return {
      kind: "broken",
      problem: `${keyName} must be the public key (an anon key or an sb_publishable_ key), never an admin or secret key.`,
    };
  }
  return hasDir ? { kind: "hosted", directoryUrl: url, directoryKey: key } : { kind: "self-hosted", url, key };
}
