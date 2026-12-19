// invite-user: an admin invites a person to their own business (modules/foundation/SPEC.md,
// "Creating a business and inviting people"). Supabase Edge Function (Deno), no dependencies.
//
// Called by the app with the signed-in person's token:
//   POST /functions/v1/invite-user   { "email": "...", "full_name": "...", "role": "owner" | "office" | "tech" }
//   POST /functions/v1/invite-user   { "resend": true, "user_id": "<uuid>" }   (Send invite again)
//
// The plan's people limit (slice 5.1): before anything is made, and again in step 2 under a lock
// (foundation_add_invited_user_within_plan), so two admins can't both take the last seat. At the
// limit: 409, step "limit", "Your plan allows 10 people. Contact us to add more."
//
// Send invite again: only for a person of the caller's business who is still invited. A new
// invite email if they never followed the first link; if they followed it but never chose a
// password (Auth then refuses a second invite), a set-password email instead. Same link target.
// Nothing is created or changed in the database.
//
// Who may call: only an active admin (role code `owner`) of an active business, checked with
// foundation_client_is_owner. The business is the caller's own, never taken from the request.
//
// Steps, all or nothing:
//   1. Supabase Auth admin: create the sign-in (refused if the email has ANY Auth user: pending
//      invite, any business, or none), then send the invite for THAT user only
//      (link -> <HBS_APP_URL>/set-password?kind=invite)
//   2. foundation_add_invited_user(...)                         -> the users row (invited)
//   3. backoffice_directory_write('add_login', ...)             -> hosted mode only
// If a step fails, what's done is undone in this order: directory login (never needed: step 3
// is last), foundation_undo_invited_user, then delete the Auth user. The answer names the step.
// Only an Auth user created by THIS call is ever undone; an existing one is never invited again,
// changed or deleted. Raw Auth or database messages go to the server log, never the answer.
//
// Server settings (never from the request; `supabase secrets set` when hosted, an env file
// locally; see .env.example). Missing or wrong: every call is refused, nothing is done.
//   HBS_MODE      "hosted" (write the directory login) or "self-hosted" (no directory)
//   HBS_APP_URL   the app's address, e.g. https://app.example.com (http(s), no path)
// Supabase provides SUPABASE_URL, SUPABASE_ANON_KEY and SUPABASE_SERVICE_ROLE_KEY. The service
// key never leaves this function.

const ADMIN_ONLY = "Only an admin can invite people.";
// The same answer whether the email is in this business, another one, or none: no probing.
const CANT_INVITE = "This email can't be invited. Contact HorseBenchSuite if this is wrong.";
const ROLES = new Set(["owner", "office", "tech"]);
const EMAIL = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

type Settings = { mode: "hosted" | "self-hosted"; appUrl: string };
const NOT_HERE = "That person isn't in this business.";
const NOT_INVITED = "Only a person who is still invited can get the invite again.";
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
// The database's own limit sentence (foundation_plan_refusal); nothing else is passed on.
const LIMIT = /^Your plan allows \d+ (person|people)\. Contact us to add more\.$/;

type Step = "settings" | "caller" | "input" | "limit" | "auth_invite" | "add_user" | "directory" |
  "resend";

function readSettings(): Settings | string {
  const mode = (Deno.env.get("HBS_MODE") ?? "").trim();
  const app = (Deno.env.get("HBS_APP_URL") ?? "").trim().replace(/\/+$/, "");
  if (mode !== "hosted" && mode !== "self-hosted") {
    return "HBS_MODE must be \"hosted\" or \"self-hosted\".";
  }
  let url: URL;
  try {
    url = new URL(app);
  } catch {
    return "HBS_APP_URL must be the app's http(s) address.";
  }
  if (!/^https?:$/.test(url.protocol) || url.pathname !== "/" || url.search || url.hash) {
    return "HBS_APP_URL must be the app's http(s) address, with no path.";
  }
  if (!Deno.env.get("SUPABASE_URL") || !Deno.env.get("SUPABASE_ANON_KEY") ||
      !Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")) {
    return "The Supabase settings (SUPABASE_URL and keys) are missing.";
  }
  return { mode, appUrl: url.origin };
}

function cors(appUrl: string | null): Record<string, string> {
  return {
    "Access-Control-Allow-Origin": appUrl ?? "null",
    "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
}

function answer(status: number, body: Record<string, unknown>, appUrl: string | null): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", ...cors(appUrl) },
  });
}

function refuse(status: number, step: Step, error: string, appUrl: string | null,
                extra: Record<string, unknown> = {}): Response {
  return answer(status, { ok: false, step, error, ...extra }, appUrl);
}

// One call to the local Supabase API with the service key (or a given bearer token).
async function api(path: string, init: { method: string; body?: unknown; bearer?: string;
                                        apikey?: string }): Promise<{ status: number; body: any }> {
  const base = Deno.env.get("SUPABASE_URL")!.replace(/\/+$/, "");
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const res = await fetch(`${base}${path}`, {
    method: init.method,
    headers: {
      apikey: init.apikey ?? service,
      Authorization: `Bearer ${init.bearer ?? service}`,
      "Content-Type": "application/json",
    },
    body: init.body === undefined ? undefined : JSON.stringify(init.body),
  });
  const text = await res.text();
  let body: any = text;
  try {
    body = text ? JSON.parse(text) : null;
  } catch { /* keep the text */ }
  return { status: res.status, body };
}

const rpc = (name: string, args: Record<string, unknown>) =>
  api(`/rest/v1/rpc/${name}`, { method: "POST", body: args });

function message(body: any): string {
  if (body && typeof body === "object") {
    return String(body.message ?? body.msg ?? body.error_description ?? body.error ?? "");
  }
  return String(body ?? "");
}

// Does this email have a Supabase Auth user? (Admin list, filtered; exact match checked here.)
// If the lookup itself fails, say yes: refusing is safer than a wrong "nothing there".
async function hasSignIn(email: string): Promise<boolean> {
  const r = await api(`/auth/v1/admin/users?filter=${encodeURIComponent(email)}&per_page=50`,
                      { method: "GET" });
  if (r.status !== 200 || !r.body || !Array.isArray(r.body.users)) return true;
  return r.body.users.some((u: any) => String(u?.email ?? "").toLowerCase() === email);
}

// Undo in the order MODULE.md gives. Returns what could NOT be undone (empty when clean).
async function undo(done: { authId?: string; usersRow?: boolean }): Promise<string[]> {
  const left: string[] = [];
  if (done.usersRow && done.authId) {
    const r = await rpc("foundation_undo_invited_user", { auth_id: done.authId });
    if (r.status >= 300) {
      console.error(`invite-user: undo users row ${done.authId}: ${message(r.body)}`);
      left.push("users row");
    }
  }
  if (done.authId && left.length === 0) {
    const r = await api(`/auth/v1/admin/users/${done.authId}`, { method: "DELETE" });
    if (r.status >= 300) {
      console.error(`invite-user: undo Auth user ${done.authId}: HTTP ${r.status} ${message(r.body)}`);
      left.push("Auth user");
    }
  } else if (done.authId) {
    left.push("Auth user");
  }
  return left;
}

async function failed(step: Step, error: string, detail: string,
                      done: { authId?: string; usersRow?: boolean }, appUrl: string,
                      status = 502): Promise<Response> {
  console.error(`invite-user: ${step} failed: ${detail}`);
  const left = await undo(done);
  if (left.length) {
    console.error(`invite-user: ${step} failed and the undo was incomplete: ${left.join("; ")}`);
    return refuse(500, step, `${error} Undo incomplete: ${left.join(", ")}.`, appUrl,
                  { left_behind: left });
  }
  return refuse(status, step, error, appUrl);
}

// Send invite again: the caller is already checked (an active admin of clientId).
async function resend(input: any, clientId: string, settings: Settings): Promise<Response> {
  const appUrl = settings.appUrl;
  const userId = String(input?.user_id ?? "").trim();
  if (!UUID.test(userId)) {
    return refuse(400, "input", "Choose the person to send the invite to again.", appUrl);
  }
  const found = await rpc("foundation_person_in_business", { client_id: clientId, user_id: userId });
  if (found.status !== 200 || !Array.isArray(found.body)) {
    console.error(`invite-user: resend lookup failed: HTTP ${found.status} ${message(found.body)}`);
    return refuse(502, "resend", "The invite couldn't be sent again.", appUrl);
  }
  const person = found.body[0];
  // Another business's person and nobody get the same answer: no probing.
  if (!person) return refuse(404, "resend", NOT_HERE, appUrl);
  if (person.status !== "invited") return refuse(409, "resend", NOT_INVITED, appUrl);
  const email = String(person.email ?? "").trim().toLowerCase();

  const redirect = encodeURIComponent(`${appUrl}/set-password?kind=invite`);
  const again = await api(`/auth/v1/invite?redirect_to=${redirect}`, {
    method: "POST", body: { email, data: { full_name: person.full_name } },
  });
  let sent = again.status === 200 && again.body?.id === userId;
  let how = "invite";
  if (again.status === 422) {
    // They followed the first link but never chose a password: Auth won't invite them again.
    // A set-password (recovery) email to the same page does the same job.
    const recover = await api(`/auth/v1/recover?redirect_to=${redirect}`, {
      method: "POST", body: { email },
    });
    sent = recover.status === 200;
    how = "recovery";
    if (!sent) {
      console.error(`invite-user: resend (recovery) failed: HTTP ${recover.status} ${message(recover.body)}`);
      if (recover.status === 429) {
        return refuse(429, "resend", "An invite was just sent. Wait a minute, then try again.", appUrl);
      }
    }
  } else if (!sent) {
    console.error(`invite-user: resend failed: HTTP ${again.status} ${message(again.body)}`);
    if (again.status === 429) {
      return refuse(429, "resend", "An invite was just sent. Wait a minute, then try again.", appUrl);
    }
  }
  if (!sent) return refuse(502, "resend", "The invite couldn't be sent again.", appUrl);
  return answer(200, { ok: true, resent: true, user_id: userId, email, how }, appUrl);
}

Deno.serve(async (req: Request): Promise<Response> => {
  const settings = readSettings();
  const appUrl = typeof settings === "string" ? null : settings.appUrl;
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors(appUrl) });
  if (req.method !== "POST") return refuse(405, "input", "Use POST.", appUrl);
  if (typeof settings === "string") {
    console.error(`invite-user: not set up: ${settings}`);
    return refuse(500, "settings", "Inviting isn't set up on this server.", null);
  }

  // ---- who is calling: an active admin of an active business, or nobody gets past here
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "").trim();
  if (!token) return refuse(403, "caller", ADMIN_ONLY, appUrl);
  const me = await api("/auth/v1/user", {
    method: "GET", bearer: token, apikey: Deno.env.get("SUPABASE_ANON_KEY")!,
  });
  const callerId = me.status === 200 && me.body && typeof me.body.id === "string" ? me.body.id : null;
  if (!callerId) return refuse(403, "caller", ADMIN_ONLY, appUrl);
  const owner = await rpc("foundation_client_is_owner", { auth_id: callerId });
  const row = owner.status === 200 && Array.isArray(owner.body) ? owner.body[0] : null;
  if (!row || row.is_owner !== true || typeof row.client_id !== "string") {
    return refuse(403, "caller", ADMIN_ONLY, appUrl);
  }
  const clientId: string = row.client_id; // the caller's business, never the request's

  // ---- what to invite
  let input: any;
  try {
    input = await req.json();
  } catch {
    return refuse(400, "input", "Send the email, full name and role as JSON.", appUrl);
  }
  if (input?.resend === true) return await resend(input, clientId, settings);

  const email = String(input?.email ?? "").trim().toLowerCase();
  const fullName = String(input?.full_name ?? "").trim();
  const role = String(input?.role ?? "").trim();
  if (!EMAIL.test(email) || email.length > 254) {
    return refuse(400, "input", "Enter a valid email address.", appUrl);
  }
  if (!fullName || fullName.length > 200) {
    return refuse(400, "input", "Enter the person's full name.", appUrl);
  }
  if (!ROLES.has(role)) return refuse(400, "input", "Choose a role: Admin, Office or Tech.", appUrl);

  // ---- the plan's people limit, before any sign-in is made or email sent (checked again in
  // step 2, under a lock)
  const room = await rpc("foundation_plan_refusal", { client_id: clientId });
  if (room.status !== 200) {
    return failed("limit", "The invite couldn't be sent (checking the plan's limit).",
                  `HTTP ${room.status} ${message(room.body)}`, {}, settings.appUrl);
  }
  if (typeof room.body === "string") {
    if (!LIMIT.test(room.body)) {
      return failed("limit", "The invite couldn't be sent (checking the plan's limit).",
                    `unexpected answer: ${room.body}`, {}, settings.appUrl);
    }
    return refuse(409, "limit", room.body, appUrl);
  }

  // ---- step 1a: create the sign-in. Auth's unique email makes this the one atomic check: if
  // the email has any Auth user (another business's pending invitee, our own, one with no users
  // row, or a second admin inviting the same email at this moment), it fails and we stop here,
  // before any invite is sent. Nothing existing is touched.
  const created = await api("/auth/v1/admin/users", {
    method: "POST", body: { email, user_metadata: { full_name: fullName } },
  });
  if (created.status !== 200 || !created.body || typeof created.body.id !== "string") {
    // Nothing was made, so nothing is undone. If the email has a sign-in now (it was there
    // already: Auth says 422; or another call made it a moment ago: Auth's unique email key
    // refused ours with a 500), it belongs to someone else: the neutral refusal.
    if (created.status === 422 || await hasSignIn(email)) {
      console.error(`invite-user: refused, the email has a sign-in. Auth said: HTTP ` +
                    `${created.status} ${message(created.body)}`);
      return refuse(409, "auth_invite", CANT_INVITE, appUrl);
    }
    return failed("auth_invite", "The invite couldn't be sent (step 1: Auth invite).",
                  `HTTP ${created.status} ${message(created.body)}`, {}, settings.appUrl);
  }
  const authId: string = created.body.id; // ours: the only Auth user this call may undo

  // ---- step 1b: send the invite for the user we just made (it has no password yet)
  const redirect = `${settings.appUrl}/set-password?kind=invite`;
  const invited = await api(`/auth/v1/invite?redirect_to=${encodeURIComponent(redirect)}`, {
    method: "POST", body: { email, data: { full_name: fullName } },
  });
  if (invited.status !== 200 || !invited.body || invited.body.id !== authId) {
    return failed("auth_invite", "The invite couldn't be sent (step 1: Auth invite).",
                  `HTTP ${invited.status} ${message(invited.body)}`, { authId }, settings.appUrl);
  }

  // ---- step 2: the users row, inside the plan's limit
  const added = await rpc("foundation_add_invited_user_within_plan", {
    client_id: clientId, auth_id: authId, email, full_name: fullName, role,
  });
  if (added.status >= 300 && added.body?.code === "23514" && LIMIT.test(message(added.body))) {
    // Another admin took the last seat a moment ago: undo ours, say why.
    return failed("limit", message(added.body), "the plan's limit was reached during the invite",
                  { authId }, settings.appUrl, 409);
  }
  if (added.status >= 300) {
    return failed("add_user", "The person couldn't be added (step 2: add the person).",
                  message(added.body), { authId }, settings.appUrl);
  }

  // ---- step 3: the directory login (hosted only)
  if (settings.mode === "hosted") {
    const login = await rpc("backoffice_directory_write", {
      action: "add_login", args: { client_id: clientId, email },
    });
    if (login.status >= 300) {
      return failed("directory", "The sign-in couldn't be added to the directory (step 3: directory).",
                    message(login.body), { authId, usersRow: true }, settings.appUrl);
    }
  }

  return answer(200, { ok: true, user_id: authId, email, role, mode: settings.mode },
                settings.appUrl);
});
