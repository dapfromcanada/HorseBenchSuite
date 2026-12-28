import { useCallback, useEffect, useState } from "react";
import { makeError, type AppError } from "@/lib/errors";
import { useSession } from "@/lib/session";
import { CANT_REACH_MESSAGE, currentClient } from "@/lib/supabase";
import { allWarnings, isDatabaseMessage, newestOnly, onlyNew, seesWholeSchedule, type ScheduleRow } from "./rules";

/**
 * Reading scheduling's view and functions from the screens, and other modules through their views
 * (jobs_job_v1, jobs_job_type_v1, customers_customer_v1, customers_site_v1, foundation_user_v1).
 * Row rules give only the signed-in person's business; the database checks every rule again on save.
 */

export function db() {
  const client = currentClient();
  if (!client) throw new Error("not connected");
  return client;
}

/** foundation_caller_can('schedule') answers, per signed-in person, asked once. */
const scheduleAnswers = new Map<string, boolean>();

/**
 * The signed-in person: id, whether they see the whole shop's schedule (seesAll: office always, a
 * tech only if they may change it), and whether they may change it: foundation_caller_can('schedule'),
 * the same check the database makes. Until that answer arrives the role's built-in default stands
 * (admin and office yes, tech no), so with no switches set nothing on screen moves.
 */
export function useMe(): { userId: string | null; seesAll: boolean; canChange: boolean; switchedOff: boolean; business: string | null } {
  const { state } = useSession();
  const userId = state.status === "signed-in" ? state.me.userId : null;
  const role = state.status === "signed-in" ? state.me.role : null;
  const [answer, setAnswer] = useState<boolean | undefined>(userId ? scheduleAnswers.get(userId) : undefined);
  useEffect(() => {
    if (!userId) return;
    const known = scheduleAnswers.get(userId);
    if (known !== undefined) {
      setAnswer(known);
      return;
    }
    let live = true;
    const client = currentClient();
    if (!client) return;
    void client.rpc("foundation_caller_can", { permission: "schedule" }).then(({ data, error }) => {
      if (error) return; // the role's default stands; the database checks again on save
      scheduleAnswers.set(userId, data === true);
      if (live) setAnswer(data === true);
    });
    return () => {
      live = false;
    };
  }, [userId]);
  if (state.status !== "signed-in") return { userId: null, seesAll: false, canChange: false, switchedOff: false, business: null };
  const office = role === "owner" || role === "office";
  const canChange = answer ?? office;
  // An office person an admin switched off gets the database's own words for it.
  return { userId: state.me.userId, seesAll: seesWholeSchedule(role, canChange), canChange, switchedOff: office && !canChange, business: state.me.businessName };
}

/**
 * Turns a refused save into the words the person sees: the database's own message when it is one
 * of the spec's, otherwise plain "couldn't save" words with the database's code to copy.
 */
export function saveError(e: { message: string; code?: string } | null, what: string, code: string, screen: string, business: string | null): AppError {
  if (e && isDatabaseMessage(e.message)) return makeError(e.message, `${code}-REFUSED`, screen, business);
  return makeError(`We couldn't save the ${what}. Try again.`, `${code}-${e?.code ?? "FAILED"}`, screen, business);
}

export type Loaded<T> = { status: "loading" } | { status: "failed"; error: AppError } | { status: "ready"; data: T };

/** Loads once (and again on reload()), with the shared "can't reach" error on failure. */
export function useLoad<T>(load: () => Promise<T | null>, code: string, screen: string, notFound: string) {
  const { business } = useMe();
  const [state, setState] = useState<Loaded<T>>({ status: "loading" });
  // Loads can overlap (the Schedule reloads when its week changes); only the newest is shown.
  const [startLoad] = useState(newestOnly);
  const run = useCallback(async () => {
    const isNewest = startLoad();
    setState({ status: "loading" });
    try {
      const data = await load();
      if (!isNewest()) return;
      if (data === null) setState({ status: "failed", error: makeError(notFound, `${code}-NOT-FOUND`, screen, business) });
      else setState({ status: "ready", data });
    } catch {
      if (!isNewest()) return;
      setState({ status: "failed", error: makeError(CANT_REACH_MESSAGE, `${code}-LOAD`, screen, business) });
    }
  }, [load, code, screen, notFound, business, startLoad]);
  // One read per load, even when React runs this effect twice (StrictMode; audit D8).
  const [isNewLoad] = useState(() => onlyNew<unknown>());
  useEffect(() => {
    if (isNewLoad(run)) void run();
  }, [run, isNewLoad]);
  // Loads again without showing "Loading…" first, so what's on the page (another module's panel,
  // with its own state) stays mounted. A failure still shows the error.
  const refresh = useCallback(async () => {
    const isNewest = startLoad();
    try {
      const data = await load();
      if (!isNewest()) return;
      if (data === null) setState({ status: "failed", error: makeError(notFound, `${code}-NOT-FOUND`, screen, business) });
      else setState({ status: "ready", data });
    } catch {
      if (!isNewest()) return;
      setState({ status: "failed", error: makeError(CANT_REACH_MESSAGE, `${code}-LOAD`, screen, business) });
    }
  }, [load, code, screen, notFound, business, startLoad]);
  return { state, reload: run, refresh };
}

/** Asks before leaving (closing or reloading the tab) while a form has unsaved changes. */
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

/** Today in the shop's own time zone (foundation_client_today(); never the device's or UTC's date). */
export async function shopToday(): Promise<string> {
  const day = must(await db().rpc("foundation_client_today")) as string | null;
  if (!day) throw new Error("no shop date");
  return day;
}

export type AssignmentRow = ScheduleRow & {
  expected_minutes: number | null;
  job_type_id: string;
  job_type_name: string;
  usual_labour_minutes: number | null;
  customer_id: string;
  site_id: string;
  /** Out on a tablet (jobs_checkout_v1): whose. Null when not out. */
  checked_out: boolean;
  checked_out_by: string | null;
  checked_out_by_name: string | null;
};
/** scheduling's own screens read v2 (v1 stays as jobs reads it, docs/CONTRACTS.md). */
export const ASSIGNMENT_VIEW = "scheduling_assignment_v2";
export const ASSIGNMENT_COLUMNS =
  "job_id, user_id, person_name, work_on, start_time, expected_minutes, problems, job_number, job_status, job_type_id, job_type_name, usual_labour_minutes, customer_id, site_id, checked_out, checked_out_by, checked_out_by_name";

/** One work order on the schedule (scheduling_work_order_v1, slice 5.2). */
export type WorkOrderScheduleRow = {
  work_order_id: string;
  job_id: string;
  job_number: number;
  number: number;
  title: string;
  status: string;
  work_on: string | null;
  start_time: string | null;
  job_status: string;
  job_type_name: string;
  customer_id: string;
  site_id: string;
  supervisor_id: string | null;
  supervisor_name: string | null;
  crew_ids: string[];
  crew_names: string[];
  warnings: string[];
  checked_out: boolean;
  /** Slice 5.4: ours, outside or client. */
  kind: string;
  /** Slice 5.4: jobs' warnings other than certification ones (no "Warning: " in front). */
  planning_warnings: string[];
  /** Slice 5.4: outside work's vendor (customers_vendor_v1), shown in place of a crew. */
  vendor_name: string | null;
  /** Slice 5.9: "Sofia Duarte is also on Job 1347 · WO 2 from 9:00 AM to 11:00 AM." (no "Warning: " in front). */
  overlap_warnings: string[];
};
export const WORK_ORDER_VIEW = "scheduling_work_order_v1";
export const WORK_ORDER_COLUMNS =
  "work_order_id, job_id, job_number, number, title, status, work_on, start_time, job_status, job_type_name, customer_id, site_id, supervisor_id, supervisor_name, crew_ids, crew_names, warnings, checked_out, kind, planning_warnings, vendor_name, overlap_warnings";

/** Is "Work orders" on for this business (jobs' setting; on by default)? */
export async function workOrdersOn(): Promise<boolean> {
  const r = await db().rpc("jobs_work_orders_on");
  if (r.error) throw r.error;
  return r.data !== false;
}

/** Work order 1's warnings for a job, after a save ('{}' = none): certifications, then overlaps (slice 5.9). */
export async function workOrderOneWarnings(jobId: string): Promise<string[]> {
  const r = must(
    await db().from(WORK_ORDER_VIEW).select("warnings, overlap_warnings").eq("job_id", jobId).eq("number", 1).maybeSingle(),
  ) as { warnings: string[]; overlap_warnings: string[] } | null;
  return r ? allWarnings(r.warnings, r.overlap_warnings) : [];
}

export type PersonOption = { user_id: string; person_name: string; role: string; can_do: boolean; reason: string | null };

/** Customer and site names, from customers' views. */
export async function loadPlaceNames(): Promise<{ customers: Map<string, string>; sites: Map<string, string> }> {
  const client = db();
  const [c, s] = await Promise.all([
    client.from("customers_customer_v1").select("id, name"),
    client.from("customers_site_v1").select("id, name"),
  ]);
  const map = (rows: { id: string; name: string }[] | null) => new Map((rows ?? []).map((r) => [r.id, r.name]));
  return { customers: map(must(c) as { id: string; name: string }[] | null), sites: map(must(s) as { id: string; name: string }[] | null) };
}

/**
 * The Schedule's Person filter: every active person in the business, by name (foundation_user_v1),
 * whether or not they have work in the week on show. None for "My schedule" (no filter there).
 */
export async function loadActivePeople(mine: boolean): Promise<[string, string][]> {
  if (mine) return [];
  const r = must(await db().from("foundation_user_v1").select("id, full_name").eq("status", "active")) as
    | { id: string; full_name: string | null }[]
    | null;
  return (r ?? [])
    .map((p): [string, string] => [p.id, p.full_name ?? ""])
    .sort((a, b) => a[1].localeCompare(b[1]) || a[0].localeCompare(b[0]));
}
