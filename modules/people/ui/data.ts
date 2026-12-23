import { currentClient } from "@/lib/supabase";
import { isDatabaseMessage, isMenuMessage, type MenuRow } from "./peopleRules";
import {
  inviteAnswerWords,
  isActionMessage,
  isPermissionMessage,
  cancelAnswerWords,
  countOpenWorkOrders,
  resendAnswerWords,
  type InviteInput,
  type WorkOrderRow,
  type PermRow,
} from "./permissionsRules";

/**
 * People's reads and writes. Everything goes through the row rules, so only the signed-in
 * person's business is ever read. The people themselves come from foundation's
 * foundation_user_v1 (docs/DEPENDENCIES.md); the business's time zone from foundation_client_v1.
 */

export type Person = { id: string; fullName: string; role: string; status: string };
export type Kind = { id: string; name: string; notes: string | null; archived: boolean };
export type Cert = {
  id: string;
  userId: string;
  kindId: string;
  issuedOn: string;
  expiresOn: string | null;
  note: string | null;
};
export type Matrix = {
  timeZone: string;
  people: Person[];
  kinds: Kind[];
  certs: Cert[];
  /** null = not chosen yet; false = "We don't track certifications". */
  tracks: boolean | null;
  /** May the signed-in person record other people's certifications (foundation_caller_can). */
  certsOn: boolean;
};

/** A database refusal with one of people's own messages, or null for anything else. */
export class Refused extends Error {}

function client() {
  const c = currentClient();
  if (!c) throw new Error("not connected");
  return c;
}

type KindRow = { id: string; name: string; notes: string | null; archived_at: string | null };
type CertRow = {
  id: string;
  user_id: string;
  kind_id: string;
  issued_on: string;
  expires_on: string | null;
  note: string | null;
};

const toKind = (r: KindRow): Kind => ({ id: r.id, name: r.name, notes: r.notes, archived: r.archived_at !== null });
const toCert = (r: CertRow): Cert => ({
  id: r.id,
  userId: r.user_id,
  kindId: r.kind_id,
  issuedOn: r.issued_on,
  expiresOn: r.expires_on,
  note: r.note,
});

const KIND_COLUMNS = "id, name, notes, archived_at";
const CERT_COLUMNS = "id, user_id, kind_id, issued_on, expires_on, note";

/** Everything the people screens show, in one go. */
export async function loadMatrix(): Promise<Matrix> {
  const c = client();
  const [biz, people, kinds, certs, settings, certsOn] = await Promise.all([
    c.from("foundation_client_v1").select("time_zone").maybeSingle(),
    c.from("foundation_user_v1").select("id, full_name, role, status").order("full_name"),
    c.from("certification_kinds").select(KIND_COLUMNS).order("name"),
    c.from("person_certifications").select(CERT_COLUMNS),
    c.from("people_settings").select("tracks_certifications").maybeSingle(),
    c.rpc("foundation_caller_can", { permission: "certifications" }),
  ]);
  for (const r of [biz, people, kinds, certs, settings, certsOn]) if (r.error) throw r.error;
  if (!biz.data) throw new Error("no business");
  return {
    timeZone: (biz.data as { time_zone: string }).time_zone,
    people: ((people.data ?? []) as Array<{ id: string; full_name: string; role: string; status: string }>).map((p) => ({
      id: p.id,
      fullName: p.full_name,
      role: p.role,
      status: p.status,
    })),
    kinds: ((kinds.data ?? []) as KindRow[]).map(toKind),
    certs: ((certs.data ?? []) as CertRow[]).map(toCert),
    tracks: settings.data ? (settings.data as { tracks_certifications: boolean }).tracks_certifications : null,
    certsOn: certsOn.data === true,
  };
}

/** Throws Refused with the database's own words when it is one of people's messages. */
function check(e: { message: string } | null): void {
  if (!e) return;
  if (isDatabaseMessage(e.message)) throw new Refused(e.message);
  throw new Error(e.message);
}

export async function addCert(userId: string, row: Omit<CertRow, "id" | "user_id">): Promise<Cert> {
  const { data, error } = await client()
    .from("person_certifications")
    .insert({ user_id: userId, ...row })
    .select(CERT_COLUMNS)
    .single();
  check(error);
  return toCert(data as CertRow);
}

export async function changeCert(id: string, row: Omit<CertRow, "id" | "user_id">): Promise<Cert> {
  const { data, error } = await client()
    .from("person_certifications")
    .update(row)
    .eq("id", id)
    .select(CERT_COLUMNS)
    .maybeSingle();
  check(error);
  if (!data) throw new Error("no row");
  return toCert(data as CertRow);
}

/**
 * Deletes one person's certification (admin and office; the database refuses anyone else with
 * its own words). Nothing deleted (someone else already did) is not an error: the reload shows it.
 */
export async function deleteCert(id: string): Promise<void> {
  const { error } = await client().from("person_certifications").delete().eq("id", id).select("id");
  check(error);
}

export async function addKind(name: string, notes: string | null): Promise<Kind> {
  const { data, error } = await client()
    .from("certification_kinds")
    .insert({ name, notes })
    .select(KIND_COLUMNS)
    .single();
  check(error);
  return toKind(data as KindRow);
}

export async function setArchived(id: string, archived: boolean): Promise<Kind> {
  const { data, error } = await client()
    .from("certification_kinds")
    .update({ archived_at: archived ? new Date().toISOString() : null })
    .eq("id", id)
    .select(KIND_COLUMNS)
    .maybeSingle();
  check(error);
  if (!data) throw new Error("no row");
  return toKind(data as KindRow);
}

// ------------------------------------------------------------------------------- menu per person
// Foundation's functions (foundation SPEC "Menu per person"); admin only, same business only. A
// refusal comes back with foundation's own sentence, thrown as Refused.

function checkMenu(e: { message: string } | null): void {
  if (!e) return;
  if (isMenuMessage(e.message)) throw new Refused(e.message);
  throw new Error(e.message);
}

type MenuDbRow = {
  module_code: string;
  name: string;
  role_default: boolean;
  choice: boolean | null;
  shown: boolean;
  changeable: boolean;
  reason: string | null;
};

/** One row per module that is on and built for the business, in menu order. */
export async function loadPersonMenu(userId: string): Promise<MenuRow[]> {
  const { data, error } = await client().rpc("foundation_person_menu", { user_id: userId });
  checkMenu(error);
  return ((data ?? []) as MenuDbRow[]).map((r) => ({
    moduleCode: r.module_code,
    name: r.name,
    roleDefault: r.role_default,
    choice: r.choice,
    shown: r.shown,
    changeable: r.changeable,
    reason: r.reason,
  }));
}

export async function setPersonMenu(userId: string, moduleCode: string, shown: boolean): Promise<void> {
  const { error } = await client().rpc("foundation_set_person_menu", { user_id: userId, module_code: moduleCode, shown });
  checkMenu(error);
}

export async function resetPersonMenu(userId: string): Promise<void> {
  const { error } = await client().rpc("foundation_reset_person_menu", { user_id: userId });
  checkMenu(error);
}

/** The setup choice: true = we track certifications, false = "We don't track certifications". */
export async function setTracks(tracks: boolean): Promise<boolean> {
  const c = client();
  const { data: existing, error: e0 } = await c.from("people_settings").select("id").maybeSingle();
  check(e0);
  const { data, error } = existing
    ? await c
        .from("people_settings")
        .update({ tracks_certifications: tracks })
        .eq("id", (existing as { id: string }).id)
        .select("tracks_certifications")
        .maybeSingle()
    : await c.from("people_settings").insert({ tracks_certifications: tracks }).select("tracks_certifications").single();
  check(error);
  if (!data) throw new Error("no row");
  return (data as { tracks_certifications: boolean }).tracks_certifications;
}

// ------------------------------------------------------------------------- permissions per person
// Foundation's functions (Phase 5 slice 5.1): the person, admin and office read; only an admin
// changes; same business only. A refusal comes back with foundation's own sentence, as Refused.

function checkPermission(e: { message: string } | null): void {
  if (!e) return;
  if (isPermissionMessage(e.message)) throw new Refused(e.message);
  throw new Error(e.message);
}

type PermDbRow = {
  permission: string;
  label: string;
  role_default: boolean;
  choice: boolean | null;
  allowed: boolean;
  changeable: boolean;
  reason: string | null;
};

/** One row per permission, in foundation's order. */
export async function loadPermissions(userId: string): Promise<PermRow[]> {
  const { data, error } = await client().rpc("foundation_person_permissions", { user_id: userId });
  checkPermission(error);
  return ((data ?? []) as PermDbRow[]).map((r) => ({
    permission: r.permission,
    label: r.label,
    roleDefault: r.role_default,
    choice: r.choice,
    allowed: r.allowed,
    changeable: r.changeable,
    reason: r.reason,
  }));
}

/** On, off, or null ("use the default"). */
export async function setPermission(userId: string, permission: string, isOn: boolean | null): Promise<void> {
  const { error } = await client().rpc("foundation_set_person_permission", { user_id: userId, permission, is_on: isOn });
  checkPermission(error);
}

// --------------------------------------------------------------------------------- invite person

/**
 * Foundation's invite-user Edge Function, with the signed-in person's token (supabase-js adds it).
 * Its refusals (admin only, the plan's people limit, an email that can't be invited, a failed step)
 * come back as Refused with its own sentence; anything else throws for "can't reach".
 */
async function callInviteUser(body: Record<string, unknown>): Promise<{ status: number; body: unknown }> {
  const { data, error } = await client().functions.invoke("invite-user", { body });
  if (!error) return { status: 200, body: data };
  const res = (error as { context?: unknown }).context;
  if (!(res instanceof Response)) throw new Error(error.message);
  return { status: res.status, body: await res.json().catch(() => null) };
}

/** The sent line, and (slice 5.10) the "We'll contact you" sentence when the shop is now past its plan. */
export async function invitePerson(input: InviteInput): Promise<{ words: string; overPlan: string | null }> {
  const { status, body } = await callInviteUser({
    full_name: input.fullName.trim(),
    email: input.email.trim(),
    role: input.role,
  });
  const answer = inviteAnswerWords(status, body, input.fullName.trim());
  if (answer.ok) return { words: answer.words, overPlan: answer.overPlan ?? null };
  if (answer.refused) throw new Refused(answer.words);
  throw new Error(`invite-user ${status}`);
}
// ------------------------------------------------------------------------- Person page actions
// Foundation's functions (slice 5.1): admin only, own business, audited. Refusals come back with
// foundation's own sentence (the last admin, the plan's limit), thrown as Refused.

function checkAction(e: { message: string } | null): void {
  if (!e) return;
  if (isActionMessage(e.message)) throw new Refused(e.message);
  throw new Error(e.message);
}

export async function setPersonRole(userId: string, role: string): Promise<void> {
  const { error } = await client().rpc("foundation_set_person_role", { user_id: userId, role });
  checkAction(error);
}

/** "disabled" (Turn off) or "active" (Turn back on); returns the status the person has now. */
export async function setPersonStatus(userId: string, status: "active" | "disabled"): Promise<string> {
  const { data, error } = await client().rpc("foundation_set_person_status", { user_id: userId, status });
  checkAction(error);
  if (typeof data !== "string") throw new Error("no status");
  return data;
}

/** Send invite again (invite-user with resend); the words to show, or Refused with its sentence. */
export async function resendInvite(userId: string, fullName: string): Promise<string> {
  const { status, body } = await callInviteUser({ resend: true, user_id: userId });
  const answer = resendAnswerWords(status, body, fullName);
  if (answer.ok) return answer.words;
  if (answer.refused) throw new Refused(answer.words);
  throw new Error(`invite-user resend ${status}`);
}

/** Cancel invite (slice 5.10, invite-user with cancel); the words to show, or Refused with its sentence. */
export async function cancelInvite(userId: string, fullName: string): Promise<string> {
  const { status, body } = await callInviteUser({ cancel: true, user_id: userId });
  const answer = cancelAnswerWords(status, body, fullName);
  if (answer.ok) return answer.words;
  if (answer.refused) throw new Refused(answer.words);
  throw new Error(`invite-user cancel ${status}`);
}

/**
 * Slice 5.10: after Turn back on, foundation's "You now have 11 people; your plan covers 10. We'll
 * contact you about your plan." sentence, or null within the plan. Throws when it can't be read.
 */
export async function loadPlanOverSentence(): Promise<string | null> {
  const { data, error } = await client().rpc("foundation_plan_over_sentence");
  if (error) throw new Error(error.message);
  return typeof data === "string" ? data : null;
}
/**
 * Slice 5.10 part G: how many work orders, not done or cancelled, the person is on as supervisor or
 * crew, from scheduling's scheduling_work_order_v1 (docs/DEPENDENCIES.md; own business, security
 * invoker: the admin asking reads them all). Throws when it can't be read; the Turn off box then
 * says it couldn't check.
 */
export async function loadOpenWorkOrders(userId: string): Promise<number> {
  const { data, error } = await client()
    .from("scheduling_work_order_v1")
    .select("work_order_id, status, supervisor_id, crew_ids")
    .not("status", "in", "(done,cancelled)")
    .or(`supervisor_id.eq.${userId},crew_ids.cs.{${userId}}`);
  if (error) throw new Error(error.message);
  return countOpenWorkOrders((data ?? []) as WorkOrderRow[], userId);
}