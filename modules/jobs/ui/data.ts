import { useCallback, useEffect, useState } from "react";
import { makeError, type AppError } from "@/lib/errors";
import { useSession } from "@/lib/session";
import { CANT_REACH_MESSAGE, currentClient } from "@/lib/supabase";
import { isDatabaseMessage, todayIn } from "./rules";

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
};
export const JOB_COLUMNS =
  "id, number, customer_id, site_id, equipment_id, job_type_id, description, due_on, status, done_on, labour_minutes, done_note, cancel_reason, created_at";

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

/** Who may add, change and cancel: an Admin (role code owner) or office person. */
export function useCanChange(): boolean {
  const { state } = useSession();
  const role = state.status === "signed-in" ? state.me.role : null;
  return role === "owner" || role === "office";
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

/** Loads once (and again on reload()), with the shared "can't reach" error on failure. */
export function useLoad<T>(load: () => Promise<T | null>, code: string, screen: string, notFound: string) {
  const business = useBusiness();
  const [state, setState] = useState<Loaded<T>>({ status: "loading" });
  const run = useCallback(async () => {
    setState({ status: "loading" });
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
  return { state, reload: run };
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
  const { data, error } = await q;
  const map = new Map<string, AssignmentView>();
  if (error) return null;
  for (const a of (data ?? []) as AssignmentView[]) map.set(a.job_id, a);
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
