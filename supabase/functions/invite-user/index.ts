// invite-user: an admin invites a person to their own business (modules/foundation/SPEC.md,
// "Creating a business and inviting people"). Supabase Edge Function (Deno), no dependencies.
//
// Called by the app with the signed-in person's token:
//   POST /functions/v1/invite-user   { "email": "...", "full_name": "...", "role": "owner" | "office" | "tech" }
//   POST /functions/v1/invite-user   { "resend": true, "user_id": "<uuid>" }   (Send invite again)
//   POST /functions/v1/invite-user   { "cancel": true, "user_id": "<uuid>" }   (Cancel invite)
//
// The plan's people limit (slice 5.10, Derek 2026-12-23): past the limit the invite is saved, and
// step 2 (foundation_add_invited_user_within_plan, under a lock) writes an overage row for our
// side. The answer then carries "over_plan": "You now have 11 people; your plan covers 10. We'll
// contact you about your plan." Within the plan there is no "over_plan".
//
// Cancel invite (slice 5.10): only for a person of the caller's business who is still invited,
// has never signed in and has no data (foundation_cancel_invite_refusal says why not). Then our
// side's undo, in its order: directory login (hosted), foundation_undo_invited_user, Auth user.
// The email is free again. The overage row, if any, stays: the shop did go over.
//
// Send invite again: only for a person of the caller's business who is still invited. A new
// invite email if they never followed the first link; if they followed it but never chose a
// password (Auth then refuses a second invite), a set-password email instead. Same link target.
// Nothing is created or changed in the database.
//
// Who may call: only an active admin (role code `owner`) of an active business, checked with
// foundation_client_is_owner. The business is the caller's own, never taken from the request.
// And a person, not an AI agent with an admin's token (audit D3): foundation_caller_is_person,
// asked with the caller's own token. Anything but a plain yes is refused.
//
// Steps, all or nothing:
//   1. Supabase Auth admin: create the sign-in (refused if the email has ANY Auth user: pending
//      invite, any business, or none), then send the invite for THAT user only
//      (link -> <HBS_APP_URL>/set-password?kind=invite)
//   2. foundation_add_invited_user_within_plan(..., by_user_id)  -> the users row (invited), and
//      the overage row if this leaves the shop over its plan
//   3. backoffice_directory_write('add_login', ...)             -> hosted mode only
// If a step fails, what's done is undone in this order: directory login (never needed: step 3
// is last), the overage row (foundation_undo_plan_overage), foundation_undo_invited_user, then
// delete the Auth user. The answer names the step.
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
const PERSON_ONLY = "A person has to do this.";
// The same answer whether the email is in this business, another one, or none: no probing.
const CANT_INVITE = "This email can't be invited. Contact HorseBenchSuite if this is wrong.";
const ROLES = new Set(["owner", "office", "tech"]);
const EMAIL = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

type Settings = { mode: "hosted" | "self-hosted"; appUrl: string };
const NOT_HERE = "That person isn't in this business.";
const NOT_INVITED = "Only a person who is still invited can get the invite again.";
const CANT_CANCEL = "The invite couldn't be cancelled.";
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
// The database's own over-the-plan sentence (foundation_plan_over_sentence); nothing else is
// passed on.
const OVER = /^You now have \d+ people; your plan covers \d+\. We'll contact you about your plan\.$/;

type Step = "settings" | "caller" | "input" | "auth_invite" | "add_user" | "directory" |
  "resend" | "cancel";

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
    // The invite didn't happen, so we're not told it went over the plan (design point B).
    const o = await rpc("foundation_undo_plan_overage", { person_id: done.authId });
    if (o.status >= 300) {
      console.error(`invite-user: undo overage row ${done.authId}: ${message(o.body)}`);
      left.push("overage row");
    }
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

// Cancel invite: the caller is already checked (an active admin of clientId).
async function cancel(input: any, clientId: string, settings: Settings): Promise<Response> {
  const appUrl = settings.appUrl;
  const userId = String(input?.user_id ?? "").trim();
  if (!UUID.test(userId)) {
    return refuse(400, "input", "Choose the person whose invite to cancel.", appUrl);
  }
  const why = await rpc("foundation_cancel_invite_refusal", { client_id: clientId, user_id: userId });
  if (why.status !== 200) {
    console.error(`invite-user: cancel check failed: HTTP ${why.status} ${message(why.body)}`);
    return refuse(502, "cancel", CANT_CANCEL, appUrl);
  }
  if (typeof why.body === "string") {
    // Another business's person and nobody get the same answer: no probing.
    return refuse(why.body === NOT_HERE ? 404 : 409, "cancel", why.body, appUrl);
  }
  const found = await rpc("foundation_person_in_business", { client_id: clientId, user_id: userId });
  const person = found.status === 200 && Array.isArray(found.body) ? found.body[0] : null;
  if (!person) {
    console.error(`invite-user: cancel lookup failed: HTTP ${found.status} ${message(found.body)}`);
    return refuse(502, "cancel", CANT_CANCEL, appUrl);
  }
  const email = String(person.email ?? "").trim().toLowerCase();

  // 1. the directory login (hosted only). Already missing is fine: nothing to take back.
  let loginRemoved = false;
  if (settings.mode === "hosted") {
    const out = await rpc("backoffice_directory_write", { action: "remove_login", args: { email } });
    if (out.status >= 300 && out.body?.code !== "P0002") {
      console.error(`invite-user: cancel, directory: ${message(out.body)}`);
      return refuse(502, "cancel", CANT_CANCEL, appUrl);
    }
    loginRemoved = out.status < 300;
  }
  // 2. the person (it checks again: still invited, never signed in, no data)
  const gone = await rpc("foundation_undo_invited_user", { auth_id: userId });
  if (gone.status >= 300) {
    console.error(`invite-user: cancel, undo person: ${message(gone.body)}`);
    if (loginRemoved) {
      const back = await rpc("backoffice_directory_write", {
        action: "add_login", args: { client_id: clientId, email },
      });
      if (back.status >= 300) {
        console.error(`invite-user: cancel, directory login not put back: ${message(back.body)}`);
        return refuse(500, "cancel", `${CANT_CANCEL} Undo incomplete: directory login.`, appUrl,
                      { left_behind: ["directory login"] });
      }
    }
    return refuse(502, "cancel", CANT_CANCEL, appUrl);
  }
  // 3. the sign-in
  const auth = await api(`/auth/v1/admin/users/${userId}`, { method: "DELETE" });
  if (auth.status >= 300) {
    console.error(`invite-user: cancel, Auth user ${userId}: HTTP ${auth.status} ${message(auth.body)}`);
    return refuse(500, "cancel", `${CANT_CANCEL} Undo incomplete: Auth user.`, appUrl,
                  { left_behind: ["Auth user"] });
  }
  return answer(200, { ok: true, cancelled: true, user_id: userId }, appUrl);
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
  const person = await api("/rest/v1/rpc/foundation_caller_is_person", {
    method: "POST", body: {}, bearer: token, apikey: Deno.env.get("SUPABASE_ANON_KEY")!,
  });
  if (person.status !== 200 || person.body !== true) return refuse(403, "caller", PERSON_ONLY, appUrl);

  // ---- what to invite
  let input: any;
  try {
    input = await req.json();
  } catch {
    return refuse(400, "input", "Send the email, full name and role as JSON.", appUrl);
  }
  if (input?.resend === true) return await resend(input, clientId, settings);
  if (input?.cancel === true) return await cancel(input, clientId, settings);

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

  // ---- step 2: the users row; past the plan it's saved and recorded (overage row, by the caller)
  const added = await rpc("foundation_add_invited_user_within_plan", {
    client_id: clientId, auth_id: authId, email, full_name: fullName, role, by_user_id: callerId,
  });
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

  // ---- over the plan? The invite is done either way; the sentence is only told.
  const extra: Record<string, unknown> = {};
  const over = await rpc("foundation_plan_over_sentence", { client_id: clientId });
  if (over.status === 200 && typeof over.body === "string" && OVER.test(over.body)) {
    extra.over_plan = over.body;
  } else if (over.status !== 200 || over.body !== null) {
    console.error(`invite-user: over-the-plan sentence: HTTP ${over.status} ${message(over.body)}`);
  }

  return answer(200, { ok: true, user_id: authId, email, role, mode: settings.mode, ...extra },
                settings.appUrl);
});
