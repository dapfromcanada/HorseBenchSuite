import { useCallback, useEffect, useState } from "react";
import { makeError, type AppError } from "@/lib/errors";
import { useSession } from "@/lib/session";
import { CANT_REACH_MESSAGE, currentClient } from "@/lib/supabase";
import { isDatabaseMessage, readableAssignment, todayIn, type CheckedInWorkOrder } from "./rules";

/**
 * Reading and writing jobs' own tables from the screens, and reading other modules through their
 * views (customers_*_v1, people_certification_kind_v1). Row rules give only the signed-in person's
 * business; the database checks every rule again on save.
 */

export type JobRow = {
  id: string;
  number: number;
  customer_id: string;
  site_id: string;
  equipment_id: string | null;
  job_type_id: string;
  description: string;
  due_on: string | null;
  status: string;
  done_on: string | null;
  labour_minutes: number | null;
  done_note: string | null;
  cancel_reason: string | null;
  created_at: string;
  /** Slice 5.2: certification warnings saved by Mark done ([] when none). */
  done_warnings: string[];
};
export const JOB_COLUMNS =
  "id, number, customer_id, site_id, equipment_id, job_type_id, description, due_on, status, done_on, labour_minutes, done_note, cancel_reason, created_at, done_warnings";

export type JobTypeRow = { id: string; name: string; usual_labour_minutes: number | null; archived_at: string | null };
export const JOB_TYPE_COLUMNS = "id, name, usual_labour_minutes, archived_at";

/** customers' views (docs/DEPENDENCIES.md). */
export type CustomerView = { id: string; name: string; archived: boolean };
export type SiteView = { id: string; customer_id: string; name: string; archived: boolean };
export type EquipmentView = { id: string; site_id: string; customer_id: string; name: string; serial: string | null; archived: boolean };
/** people's view of certification kinds. */
export type KindView = { id: string; name: string; archived: boolean };

export function db() {
  const client = currentClient();
  if (!client) throw new Error("not connected");
  return client;
}

/**
 * An Admin (role code owner) or office person: the Invoice and Parts pieces (money's and
 * inventory's own checks) and Reviewed. The database still asks its office check for those.
 */
export function useIsOffice(): boolean {
  const { state } = useSession();
  const role = state.status === "signed-in" ? state.me.role : null;
  return role === "owner" || role === "office";
}

/** The last answer per person and permission, so a screen doesn't flicker when it opens again. */
const answers = new Map<string, boolean>();

/**
 * One of foundation's permissions (slice 5.1), asked of the database (foundation_caller_can).
 * Until it answers, the role decides as before (with nobody's switches touched they agree). The
 * database checks again on every save.
 */
function usePermission(permission: "jobs" | "schedule" | "quotes" | "billing"): boolean {
  const { state } = useSession();
  const userId = state.status === "signed-in" ? state.me.userId : null;
  const key = userId ? `${userId}:${permission}` : null;
  const byRole = useIsOffice();
  const [answer, setAnswer] = useState<boolean | undefined>(key ? answers.get(key) : undefined);
  useEffect(() => {
    if (!key) return;
    let live = true;
    void (async () => {
      try {
        const { data, error } = await db().rpc("foundation_caller_can", { permission });
        if (error || typeof data !== "boolean") return;
        answers.set(key, data);
        if (live) setAnswer(data);
      } catch {
        // Not reachable: the role decides; the database refuses anything it shouldn't allow.
      }
    })();
    return () => {
      live = false;
    };
  }, [key, permission]);
  return answer ?? byRole;
}

/** Add, change and cancel jobs and job types, and mark someone else's job done: 'jobs'. */
export function useCanChange(): boolean {
  return usePermission("jobs");
}

/** Scheduling's buttons on the Job page (Schedule, Move, Take off schedule, Recall): 'schedule'. */
export function useCanSchedule(): boolean {
  return usePermission("schedule");
}

/** Slice 5.5: write quotes and change orders ('quotes', foundation's). The Jobs page's "New quote". */
export function useCanQuote(): boolean {
  return usePermission("quotes");
}

/** Slice 5.6: make invoices ('billing', foundation's). The Work order page's "Billing" tab (money's piece). */
export function useCanBill(): boolean {
  return usePermission("billing");
}

/**
 * Slice 5.6: does money_job_billing_v1 have a row for this job? It has one only for a job made
 * from a quote, and only for someone with 'billing'. Not readable: false (the Billing tab hides).
 */
export async function loadJobHasBilling(jobId: string): Promise<boolean> {
  try {
    const { data, error } = await db().from("money_job_billing_v1").select("job_id").eq("job_id", jobId).maybeSingle();
    return !error && !!data;
  } catch {
    return false;
  }
}

// ---------------------------------------------------------------- quotes (slice 5.5, money's)

/**
 * money_quotes_required(): with "Quotes required" on, the Jobs page offers "New quote" in place of
 * "Add job". Any failure reads as off, so the page stays as it was.
 */
export async function loadQuotesRequired(): Promise<boolean> {
  try {
    const { data, error } = await db().rpc("money_quotes_required");
    return !error && data === true;
  } catch {
    return false;
  }
}

/** money_job_agreed_v1: the job's quote number and agreed total ("Quoted $17,950 + CO-1 $3,200 = $21,150"). */
export type JobAgreed = { quote_number: string; words: string };

/**
 * The agreed total of a job made from a quote. Only with 'quotes': money's view gives no rows
 * without it, so a tech sees nothing. null: none, or it can't be read.
 */
export async function loadJobAgreed(jobId: string): Promise<JobAgreed | null> {
  try {
    const { data, error } = await db().from("money_job_agreed_v1").select("quote_number, words").eq("job_id", jobId).maybeSingle();
    return error || !data ? null : (data as JobAgreed);
  } catch {
    return null;
  }
}

/** The change order's label ("CO-1", money_change_order_v1; 'quotes' only). null: none, or not readable. */
export async function loadChangeOrderLabel(changeOrderId: string | null): Promise<string | null> {
  if (!changeOrderId) return null;
  try {
    const { data, error } = await db().from("money_change_order_v1").select("label").eq("id", changeOrderId).maybeSingle();
    return error || !data ? null : ((data as { label: string }).label ?? null);
  } catch {
    return null;
  }
}

export function useBusiness(): string | null {
  const { state } = useSession();
  return state.status === "signed-in" ? state.me.businessName : null;
}

/**
 * Turns a refused save into the words the person sees: the database's own message when it is one
 * of the spec's, otherwise plain "couldn't save" words with the database's code to copy.
 */
export function saveError(
  e: { message: string; code?: string } | null,
  what: string,
  code: string,
  screen: string,
  business: string | null,
): AppError {
  if (e && isDatabaseMessage(e.message)) return makeError(e.message, `${code}-REFUSED`, screen, business);
  return makeError(`We couldn't save the ${what}. Try again.`, `${code}-${e?.code ?? "FAILED"}`, screen, business);
}

export type Loaded<T> = { status: "loading" } | { status: "failed"; error: AppError } | { status: "ready"; data: T };

/**
 * Loads once (and again on reload()), with the shared "can't reach" error on failure. refresh()
 * loads again without showing "Loading…" first, so the page (and its open tab) stays on screen.
 */
export function useLoad<T>(load: () => Promise<T | null>, code: string, screen: string, notFound: string) {
  const business = useBusiness();
  const [state, setState] = useState<Loaded<T>>({ status: "loading" });
  const run = useCallback(async (quiet = false) => {
    if (!quiet) setState({ status: "loading" });
    try {
      const data = await load();
      if (data === null) {
        setState({ status: "failed", error: makeError(notFound, `${code}-NOT-FOUND`, screen, business) });
      } else {
        setState({ status: "ready", data });
      }
    } catch {
      setState({ status: "failed", error: makeError(CANT_REACH_MESSAGE, `${code}-LOAD`, screen, business) });
    }
  }, [load, code, screen, notFound, business]);
  useEffect(() => {
    void run();
  }, [run]);
  return { state, reload: () => run(), refresh: () => run(true) };
}

/** Asks before leaving (closing or reloading the tab) while a form has unsaved changes (§10). */
export function useAskBeforeLeaving(dirty: boolean) {
  useEffect(() => {
    if (!dirty) return;
    const ask = (e: BeforeUnloadEvent) => e.preventDefault();
    window.addEventListener("beforeunload", ask);
    return () => window.removeEventListener("beforeunload", ask);
  }, [dirty]);
}

/** Throws the Supabase error, if any, so callers can treat both kinds the same way. */
export function must<T>(r: { data: T | null; error: { message: string; code?: string } | null }): T | null {
  if (r.error) throw r.error;
  return r.data;
}

/** "2026-12-05" -> "Dec 5, 2026" (a date with no time: never shifted by time zone). */
export function dateWords(day: string | null): string {
  if (!day) return "";
  const [y, m, d] = day.split("-").map(Number);
  if (!y || !m || !d) return day;
  return new Date(Date.UTC(y, m - 1, d)).toLocaleDateString("en-CA", { month: "short", day: "numeric", year: "numeric", timeZone: "UTC" });
}

/** Everything a job screen names: customers, sites, machines, job types and certification kinds. */
export type Names = {
  customers: CustomerView[];
  sites: SiteView[];
  machines: EquipmentView[];
  types: JobTypeRow[];
  kinds: KindView[];
  required: Map<string, string[]>;
};

export async function loadNames(): Promise<Names> {
  const client = db();
  const [c, s, e, t, k, r] = await Promise.all([
    client.from("customers_customer_v1").select("id, name, archived").order("name"),
    client.from("customers_site_v1").select("id, customer_id, name, archived").order("name"),
    client.from("customers_equipment_v1").select("id, site_id, customer_id, name, serial, archived").order("name"),
    client.from("job_types").select(JOB_TYPE_COLUMNS).order("name"),
    client.from("people_certification_kind_v1").select("id, name, archived").order("name"),
    client.from("jobs_job_type_v1").select("id, required_kind_ids"),
  ]);
  const required = new Map<string, string[]>();
  for (const row of (must(r) ?? []) as { id: string; required_kind_ids: string[] }[]) required.set(row.id, row.required_kind_ids);
  return {
    customers: (must(c) ?? []) as CustomerView[],
    sites: (must(s) ?? []) as SiteView[],
    machines: (must(e) ?? []) as EquipmentView[],
    types: (must(t) ?? []) as JobTypeRow[],
    kinds: (must(k) ?? []) as KindView[],
    required,
  };
}

/** A job type's certifications in words: "Hydraulics repair, Lockout/tagout", or "None". */
export function requiredWords(names: Names, typeId: string): string {
  const ids = names.required.get(typeId) ?? [];
  const words = ids.map((id) => names.kinds.find((k) => k.id === id)?.name ?? "").filter(Boolean).sort((a, b) => a.localeCompare(b));
  return words.length ? words.join(", ") : "None";
}

// ---------------------------------------------------------------- scheduling and the shop's date (slice h)

/** scheduling's view (docs/DEPENDENCIES.md; shape agreed by mail 2026-12-06). problems: short phrases, [] when fine. */
export type AssignmentView = {
  job_id: string;
  user_id: string;
  person_name: string;
  work_on: string;
  start_time: string | null;
  problems: string[] | null;
};
const ASSIGNMENT_COLUMNS = "job_id, user_id, person_name, work_on, start_time, problems";

/**
 * Who is assigned when, by job id. Only for showing: the database checks the assignment itself
 * before anything is marked. null when scheduling's view can't be read (not installed yet): the
 * screens then say so, never "nobody assigned" (a wrong answer).
 */
export async function loadAssignments(jobIds?: string[]): Promise<Map<string, AssignmentView> | null> {
  let q = db().from("scheduling_assignment_v1").select(ASSIGNMENT_COLUMNS);
  if (jobIds) q = q.in("job_id", jobIds);
  const [{ data, error }, names] = await Promise.all([q, loadShopNames()]);
  const map = new Map<string, AssignmentView>();
  if (error) return null;
  // A person the reader can't read (a tech, someone else's job): their name from the names view
  // (slice 5.9), and no problems.
  for (const a of (data ?? []) as (Omit<AssignmentView, "person_name"> & { person_name: string | null })[]) map.set(a.job_id, readableAssignment(a, names));
  return map;
}

/**
 * Slice 5.9: everyone's name in the signed-in person's own shop, by user id
 * (foundation_person_name_v1: names only; techs read it too). Empty when it can't be read: the
 * screens then fall back to "Someone else".
 */
export async function loadShopNames(): Promise<Map<string, string>> {
  const { data, error } = await db().from("foundation_person_name_v1").select("user_id, full_name");
  const map = new Map<string, string>();
  if (error) return map;
  for (const p of (data ?? []) as { user_id: string; full_name: string }[]) map.set(p.user_id, p.full_name);
  return map;
}

/** The shop's own date today ("2026-12-05"), from its time zone in foundation_client_v1. */
export async function loadShopToday(): Promise<string> {
  const row = must(await db().from("foundation_client_v1").select("time_zone").maybeSingle()) as { time_zone: string } | null;
  if (!row?.time_zone) throw new Error("no business");
  return todayIn(row.time_zone);
}

/** The signed-in person's user id (foundation's users.id = the sign-in's id). */
export function useMyId(): string | null {
  const { state } = useSession();
  return state.status === "signed-in" ? state.me.userId : null;
}

// ---------------------------------------------------------------- field work (Phase 2, slice j)

/** jobs_checkout_v1: one row per job that is out on a tablet now. */
export type CheckoutView = { job_id: string; checkout_id: string; user_id: string; person_name: string; device_id: string; work_on: string; checked_out_at: string };

/** jobs_field_work_v1: one row per time entry, note or photo from a check-in. */
export type FieldItem = {
  job_id: string;
  kind: "time" | "note" | "photo";
  item_id: string;
  checkin_id: string;
  user_id: string;
  needs_review: boolean;
  problems: string[];
  reviewed: boolean;
  work_on: string | null;
  minutes: number | null;
  body: string | null;
  storage_path: string | null;
  caption: string | null;
  at: string | null;
};

/** A check-in, with its check-out's job and person (job_checkins, embedded job_checkouts). */
export type CheckinRow = {
  id: string;
  outcome: "applied" | "needs_review";
  problems: string[];
  /** Slice 5.2: certification warnings kept with the check-in ([] when none). */
  warnings: string[];
  done_on: string | null;
  received_at: string;
  reviewed_at: string | null;
  review_note: string | null;
  job_checkouts: { job_id: string; user_id: string };
};
const CHECKIN_COLUMNS = "id, outcome, problems, warnings, done_on, received_at, reviewed_at, review_note, job_checkouts!inner(job_id, user_id)";

/** Who has which job out. null when the view can't be read: the screens then say nothing rather than a wrong "not out". */
export async function loadCheckouts(jobIds?: string[]): Promise<Map<string, CheckoutView> | null> {
  let q = db().from("jobs_checkout_v1").select("job_id, checkout_id, user_id, person_name, device_id, work_on, checked_out_at");
  if (jobIds) q = q.in("job_id", jobIds);
  const { data, error } = await q;
  if (error) return null;
  const map = new Map<string, CheckoutView>();
  for (const c of (data ?? []) as CheckoutView[]) map.set(c.job_id, c);
  return map;
}

/** One job's check-ins (newest first) and field work. */
export async function loadFieldWork(jobId: string): Promise<{ checkins: CheckinRow[]; items: FieldItem[] }> {
  const [c, i] = await Promise.all([
    db().from("job_checkins").select(CHECKIN_COLUMNS).eq("job_checkouts.job_id", jobId).order("received_at", { ascending: false }),
    db().from("jobs_field_work_v1").select("*").eq("job_id", jobId),
  ]);
  return { checkins: (must(c) ?? []) as unknown as CheckinRow[], items: (must(i) ?? []) as FieldItem[] };
}

/** Ids of the jobs with a check-in that still needs review (the Jobs list's "Needs review" filter). */
export async function loadNeedsReview(): Promise<Set<string>> {
  const rows = must(
    await db().from("job_checkins").select("job_checkouts!inner(job_id)").eq("outcome", "needs_review").is("reviewed_at", null),
  ) as unknown as { job_checkouts: { job_id: string } }[] | null;
  return new Set((rows ?? []).map((r) => r.job_checkouts.job_id));
}

/** The shop's time zone (foundation_client_v1), for turning a moment into the shop's own date. */
export async function loadTimeZone(): Promise<string> {
  const row = must(await db().from("foundation_client_v1").select("time_zone").maybeSingle()) as { time_zone: string } | null;
  if (!row?.time_zone) throw new Error("no business");
  return row.time_zone;
}

/**
 * Is this module on for the signed-in person's business (foundation_module_is_on)? Phase 3: the
 * Job page shows inventory's Parts tab and money's Invoice piece only when theirs is on. Any
 * failure reads as off: a hidden piece is safer than one that can't work.
 */
export async function loadModuleOn(code: string): Promise<boolean> {
  const { data, error } = await db().rpc("foundation_module_is_on", { module: code });
  return !error && data === true;
}

// ---------------------------------------------------------------- work orders (Phase 5, slice 5.2)

/** work_order_v1: one row per work order (work order 1 shows its job's assignment day). */
export type WorkOrderRow = {
  id: string;
  job_id: string;
  job_number: number;
  number: number;
  title: string;
  status: string;
  work_on: string | null;
  start_time: string | null;
  expected_minutes: number | null;
  notes: string | null;
  required_kind_ids: string[];
  /** Slice 5.4: ours (our crew, tablet, time), outside (a contractor) or client (the customer). */
  kind: WorkOrderKind;
  /** Slice 5.4: outside work only. */
  vendor_id: string | null;
  vendor_quote_good_until: string | null;
  /** Slice 5.5: the change order that added it (money's), or null. */
  change_order_id: string | null;
};
const WORK_ORDER_COLUMNS =
  "id, job_id, job_number, number, title, status, work_on, start_time, expected_minutes, notes, required_kind_ids, kind, vendor_id, vendor_quote_good_until, change_order_id";

export type WorkOrderKind = "ours" | "outside" | "client";

/** One job's work orders, in number order. */
export async function loadWorkOrders(jobId: string): Promise<WorkOrderRow[]> {
  return (must(await db().from("work_order_v1").select(WORK_ORDER_COLUMNS).eq("job_id", jobId).order("number")) ?? []) as WorkOrderRow[];
}

/**
 * Is "Work orders" on for the signed-in person's business (jobs_work_orders_on; on by default)?
 * Any failure reads as off: the Job page then looks as it did before work orders.
 */
export async function loadWorkOrdersOn(): Promise<boolean> {
  const { data, error } = await db().rpc("jobs_work_orders_on");
  return !error && data === true;
}

/**
 * scheduling_work_order_v1 (slice 5.2 step 2): who is on each work order, and its warnings (each
 * already "Warning: ..."). By work order id. null when the view can't be read: the screens then
 * fall back to work order 1's assignment.
 */
export type WorkOrderPeople = {
  work_order_id: string;
  supervisor_id: string | null;
  supervisor_name: string | null;
  /** Same order as crew_names (the crew picker's Remove buttons). */
  crew_ids: string[] | null;
  crew_names: string[] | null;
  warnings: string[] | null;
};
export async function loadWorkOrderPeople(jobId: string): Promise<Map<string, WorkOrderPeople> | null> {
  const { data, error } = await db()
    .from("scheduling_work_order_v1")
    .select("work_order_id, supervisor_id, supervisor_name, crew_ids, crew_names, warnings")
    .eq("job_id", jobId);
  if (error) return null;
  const map = new Map<string, WorkOrderPeople>();
  for (const p of (data ?? []) as WorkOrderPeople[]) map.set(p.work_order_id, p);
  return map;
}

/** Slice 5.3: who has which work order out (jobs_work_order_checkout_v1), by work order id. null when it can't be read. */
export async function loadWorkOrderCheckouts(jobId: string): Promise<Map<string, string> | null> {
  const { data, error } = await db().from("jobs_work_order_checkout_v1").select("work_order_id, person_name").eq("job_id", jobId);
  if (error) return null;
  const map = new Map<string, string>();
  for (const c of (data ?? []) as { work_order_id: string; person_name: string | null }[]) map.set(c.work_order_id, c.person_name ?? "someone");
  return map;
}

/** Slice 5.3: one time line from a check-in, with its work order (jobs_field_work_v1, kind 'time'). */
export type TimeLine = {
  item_id: string;
  work_order_id: string;
  user_id: string;
  work_on: string | null;
  minutes: number;
  needs_review: boolean;
};

/** One job's time lines (a tech reads only their own: the row rules). */
export async function loadTimeLines(jobId: string): Promise<TimeLine[]> {
  return (must(
    await db()
      .from("jobs_field_work_v1")
      .select("item_id, work_order_id, user_id, work_on, minutes, needs_review")
      .eq("job_id", jobId)
      .eq("kind", "time")
      .order("work_on"),
  ) ?? []) as TimeLine[];
}

/**
 * The business's active people, by name (foundation_user_v1), for the Work order page's supervisor
 * and crew picker. Only the office reads everyone; the picker shows only with 'schedule'. The
 * database checks each person again (scheduling_person_for_work_order).
 */
export async function loadActivePeople(): Promise<{ id: string; full_name: string }[]> {
  const { data, error } = await db().from("foundation_user_v1").select("id, full_name").eq("status", "active").order("full_name");
  if (error) throw new Error(error.message);
  return (data ?? []) as { id: string; full_name: string }[];
}

/** People's names by id (slice 5.9: foundation_person_name_v1, names only, so a tech reads them too). */
export async function loadPersonNames(ids: string[]): Promise<Map<string, string>> {
  const map = new Map<string, string>();
  if (!ids.length) return map;
  const { data } = await db().from("foundation_person_name_v1").select("user_id, full_name").in("user_id", ids);
  for (const u of (data ?? []) as { user_id: string; full_name: string }[]) map.set(u.user_id, u.full_name);
  return map;
}

/** Certification names for a list of kind ids, sorted: "Forklift, Welding", or "None". */
export function kindWords(names: Names, ids: string[]): string {
  const words = ids.map((id) => names.kinds.find((k) => k.id === id)?.name ?? "").filter(Boolean).sort((a, b) => a.localeCompare(b));
  return words.length ? words.join(", ") : "None";
}

// ---------------------------------------------------------------- planning (Phase 5, slice 5.4)

/**
 * jobs_work_order_warnings_v1: every warning per work order (certifications, waits-for, permits),
 * in order, each with "Warning: " in front as the screens have always shown them. By work order
 * id. null when the view can't be read: the screens then fall back to scheduling's warnings.
 */
export async function loadWarnings(jobId: string): Promise<Map<string, string[]> | null> {
  const { data, error } = await db()
    .from("jobs_work_order_warnings_v1")
    .select("work_order_id, message, position")
    .eq("job_id", jobId)
    .order("number")
    .order("position");
  if (error) return null;
  const map = new Map<string, string[]>();
  for (const w of (data ?? []) as { work_order_id: string; message: string }[]) {
    map.set(w.work_order_id, [...(map.get(w.work_order_id) ?? []), `Warning: ${w.message}`]);
  }
  return map;
}

/**
 * Slice 5.7: the job's to_buy warnings (jobs_work_order_warnings_v1, kind to_buy), each with
 * "Warning: " in front, for the Job page with work orders off. [] when none or unreadable.
 */
export async function loadToBuyWarnings(jobId: string): Promise<string[]> {
  const { data, error } = await db()
    .from("jobs_work_order_warnings_v1")
    .select("message")
    .eq("job_id", jobId)
    .eq("kind", "to_buy")
    .order("number")
    .order("position");
  if (error) return [];
  return ((data ?? []) as { message: string }[]).map((w) => `Warning: ${w.message}`);
}

/**
 * Audit D5 (Derek 2026-12-24): the named certification problems kept when the job's work was done
 * (job_cert_warnings: Mark done, check-in, work order done, and those moved there from before).
 * The database lets only an admin, the person named and people with the certifications permission
 * read a row, so everyone else gets none; can't read = none (the unnamed warning still shows).
 */
export async function loadCertNames(jobId: string): Promise<string[]> {
  const { data, error } = await db()
    .from("job_cert_warnings")
    .select("message")
    .eq("job_id", jobId)
    .in("source", ["mark_done", "check_in", "work_order_done", "before_d5"])
    .order("created_at")
    .order("id");
  if (error) return [];
  return [...new Set(((data ?? []) as { message: string }[]).map((w) => w.message))];
}

/**
 * Explore #10 (2026-12-27): after a check-in landed, which work order it was and how many others on
 * the job are still open or scheduled (job_checkouts: a tech reads their own; work_orders: the
 * business). "unknown" when it can't be read (no signal, or no row): the screen then says words
 * that are true either way.
 */
export async function loadCheckedInWorkOrder(checkoutId: string): Promise<CheckedInWorkOrder | "unknown"> {
  try {
    const out = await db().from("job_checkouts").select("job_id, work_order_id").eq("id", checkoutId).maybeSingle();
    const c = out.data as { job_id: string; work_order_id: string } | null;
    if (out.error || !c) return "unknown";
    const all = await db().from("work_orders").select("id, number, status").eq("job_id", c.job_id);
    const rows = (all.data ?? []) as { id: string; number: number; status: string }[];
    const mine = rows.find((w) => w.id === c.work_order_id);
    if (all.error || !mine) return "unknown";
    return {
      number: mine.number,
      several: rows.filter((w) => w.status !== "cancelled").length > 1,
      more: rows.filter((w) => w.id !== mine.id && (w.status === "open" || w.status === "scheduled")).length,
    };
  } catch {
    return "unknown";
  }
}

/** Which work orders each one waits for (work_order_waits_for), by work order id. */
export async function loadWaitsFor(workOrderIds: string[]): Promise<Map<string, string[]>> {
  const map = new Map<string, string[]>();
  if (!workOrderIds.length) return map;
  const rows = (must(await db().from("work_order_waits_for").select("work_order_id, waits_for_id").in("work_order_id", workOrderIds)) ?? []) as {
    work_order_id: string;
    waits_for_id: string;
  }[];
  for (const r of rows) map.set(r.work_order_id, [...(map.get(r.work_order_id) ?? []), r.waits_for_id]);
  return map;
}

export type DocumentKind = "instructions" | "drawing" | "sign_off" | "vendor_quote" | "permit" | "other";
export const DOCUMENT_KINDS: { id: DocumentKind; label: string }[] = [
  { id: "instructions", label: "Instructions" },
  { id: "drawing", label: "Drawing" },
  { id: "sign_off", label: "Sign-off sheet" },
  { id: "vendor_quote", label: "Vendor quote" },
  { id: "permit", label: "Permit" },
  { id: "other", label: "Other" },
];
export const documentKindLabel = (k: string) => DOCUMENT_KINDS.find((d) => d.id === k)?.label ?? "Other";

/** work_order_documents: a file on a work order (or the whole job when work_order_id is null). */
export type DocumentRow = {
  id: string;
  job_id: string;
  work_order_id: string | null;
  permit_id: string | null;
  kind: DocumentKind;
  file_name: string;
  storage_path: string;
  uploaded_at: string;
};

/** One job's documents a person may read (a tech: only work orders they're on), oldest first. */
export async function loadDocuments(jobId: string): Promise<DocumentRow[]> {
  return (must(
    await db()
      .from("work_order_documents")
      .select("id, job_id, work_order_id, permit_id, kind, file_name, storage_path, uploaded_at")
      .eq("job_id", jobId)
      .order("uploaded_at"),
  ) ?? []) as DocumentRow[];
}

/** The largest file the job-documents folder takes: 20 MB. */
export const DOCUMENT_MAX_BYTES = 20 * 1024 * 1024;
const DOCUMENT_TYPES: Record<string, string> = { "application/pdf": "pdf", "image/jpeg": "jpg", "image/png": "png" };

/** The extension for a PDF, JPG or PNG file, or null for anything else (by type, then by name). */
export function documentExtension(file: { type: string; name: string }): string | null {
  const byType = DOCUMENT_TYPES[file.type];
  if (byType) return byType;
  const m = /\.(pdf|jpe?g|png)$/i.exec(file.name);
  const ext = m?.[1]?.toLowerCase();
  return ext ? (ext === "jpeg" ? "jpg" : ext) : null;
}

/** Puts a file in the business's folder for the job, then saves its row. Throws the server's error. */
export async function addDocument(args: {
  jobId: string;
  workOrderId: string | null;
  kind: DocumentKind;
  file: File;
}): Promise<void> {
  const ext = documentExtension(args.file);
  // The folder is the business's own: its id comes from the job row (the wall gives only ours).
  const owner = must(await db().from("jobs").select("client_id").eq("id", args.jobId).maybeSingle()) as { client_id: string } | null;
  if (!owner) throw new Error("This record belongs to another business.");
  const path = `${owner.client_id}/${args.jobId}/${crypto.randomUUID()}.${ext ?? "bin"}`;
  const type = ext === "pdf" ? "application/pdf" : ext === "png" ? "image/png" : "image/jpeg";
  const up = await db().storage.from("job-documents").upload(path, args.file, { contentType: type, upsert: false });
  if (up.error) throw up.error;
  const { error } = await db().from("work_order_documents").insert({
    job_id: args.jobId,
    work_order_id: args.workOrderId,
    kind: args.kind,
    file_name: args.file.name,
    storage_path: path,
  });
  if (error) throw error;
}

/** A short-lived link to open a document (own business only; a tech only theirs). */
export async function documentLink(path: string): Promise<string | null> {
  const { data, error } = await db().storage.from("job-documents").createSignedUrl(path, 3600);
  return error ? null : data.signedUrl;
}

export type PermitStatus = "needed" | "applied" | "approved";
export const PERMIT_STATUSES: { id: PermitStatus; label: string }[] = [
  { id: "needed", label: "Needed" },
  { id: "applied", label: "Applied" },
  { id: "approved", label: "Approved" },
];

/**
 * job_permits, with the work orders that need each one. cost_cents (audit D6, 2026-12-24) comes
 * from job_permit_costs, read only with see_cost: undefined when the person can't see costs, null
 * when there is none.
 */
export type PermitRow = {
  id: string;
  job_id: string;
  kind: string;
  issued_by: string | null;
  number: string | null;
  cost_cents: number | null | undefined;
  status: PermitStatus;
  valid_from: string | null;
  valid_to: string | null;
  notes: string | null;
  work_order_ids: string[];
};

/** One job's permits a person may read (a tech: only those of work orders they're on). */
export async function loadPermits(jobId: string): Promise<PermitRow[]> {
  const [rowsAnswer, seesCost] = await Promise.all([
    db()
      .from("job_permits")
      .select("id, job_id, kind, issued_by, number, status, valid_from, valid_to, notes")
      .eq("job_id", jobId)
      .order("created_at"),
    loadSeesCost(),
  ]);
  const rows = (must(rowsAnswer) ?? []) as Omit<PermitRow, "work_order_ids" | "cost_cents">[];
  if (!rows.length) return [];
  const ids = rows.map((r) => r.id);
  const [linksAnswer, costsAnswer] = await Promise.all([
    db().from("job_permit_work_orders").select("permit_id, work_order_id").in("permit_id", ids),
    seesCost ? db().from("job_permit_costs").select("permit_id, cost_cents").in("permit_id", ids) : null,
  ]);
  const links = (must(linksAnswer) ?? []) as { permit_id: string; work_order_id: string }[];
  const costs = new Map(
    ((costsAnswer ? must(costsAnswer) : null) ?? ([] as { permit_id: string; cost_cents: number }[])).map(
      (c: { permit_id: string; cost_cents: number }) => [c.permit_id, c.cost_cents] as const,
    ),
  );
  return rows.map((r) => ({
    ...r,
    cost_cents: seesCost ? (costs.get(r.id) ?? null) : undefined,
    work_order_ids: links.filter((l) => l.permit_id === r.id).map((l) => l.work_order_id),
  }));
}

/** A short-lived link to show a photo from the job-photos folder (row rules: own business only). */
export async function photoLink(path: string): Promise<string | null> {
  const { data, error } = await db().storage.from("job-photos").createSignedUrl(path, 3600);
  return error ? null : data.signedUrl;
}

// ---------------------------------------------------------------- Slice 5.4: vendors (customers' list)

export type VendorOption = { id: string; name: string; archived: boolean };

/** The business's vendors, from customers' view (every app user reads names). */
export async function loadVendors(): Promise<VendorOption[]> {
  return (must(await db().from("customers_vendor_v1").select("id, name, archived").order("name")) ?? []) as VendorOption[];
}

/** Does the signed-in person see costs (see_cost)? false when it can't be asked. */
export async function loadSeesCost(): Promise<boolean> {
  const { data, error } = await db().rpc("jobs_caller_sees_cost");
  return !error && data === true;
}

/** An outside work order's vendor cost in cents; null when none, or not allowed to see it. */
export async function loadVendorCost(workOrderId: string): Promise<number | null> {
  const row = must(await db().from("work_order_vendor_costs").select("cost_cents").eq("work_order_id", workOrderId).maybeSingle()) as
    | { cost_cents: number }
    | null;
  return row ? row.cost_cents : null;
}