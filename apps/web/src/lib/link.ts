import { jwtPayload } from "./app-mode";

/**
 * What an invite or reset link brought with it. Read ONCE at start-up, before the Supabase
 * client reads the session out of the address and clears it, so main.tsx imports this first.
 *
 * Supabase Auth sends the person back to /set-password with, in the hash:
 *   #access_token=...&type=recovery   (reset link)   or   type=invite   (invite link)
 *   #error=access_denied&error_code=otp_expired&...  (an old or used link)
 * An expired link no longer says which kind it was, so our own redirect adds ?kind=reset or
 * ?kind=invite (Forgot password does; whoever sends invites must too).
 *
 * Hosted mode: the link carries no database address. `tokenEmail` is the email inside the
 * link's access token (read, not trusted); the app asks the directory where that email's
 * business lives and hands the token only to that address. A made-up token is then refused by
 * the real database, and the person sees the expired-link message.
 */

export type LinkInfo = {
  type: "recovery" | "invite" | null;
  errorCode: string | null;
  kind: "reset" | "invite" | null;
  tokenEmail: string | null;
};

function read(): LinkInfo {
  if (typeof window === "undefined") return { type: null, errorCode: null, kind: null, tokenEmail: null };
  const hash = new URLSearchParams(window.location.hash.replace(/^#/, ""));
  const query = new URLSearchParams(window.location.search);
  const type = hash.get("type");
  const kind = query.get("kind");
  const token = hash.get("access_token");
  const claim = token ? jwtPayload(token)?.email : null;
  return {
    type: type === "recovery" || type === "invite" ? type : null,
    errorCode: hash.get("error_code") ?? query.get("error_code") ?? (hash.get("error") ? "link_error" : null),
    kind: kind === "reset" || kind === "invite" ? kind : null,
    tokenEmail: typeof claim === "string" && claim.includes("@") ? claim.trim().toLowerCase() : null,
  };
}

export const arrivedWith: LinkInfo = read();
