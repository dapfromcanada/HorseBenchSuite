import { useCallback, useEffect, useRef, useState } from "react";
import { makeError, type AppError } from "@/lib/errors";
import { useSession } from "@/lib/session";
import { CANT_REACH_MESSAGE, currentClient } from "@/lib/supabase";
import { isDatabaseMessage, type BuyLine, type JobMove, type StockRow } from "./rules";

/**
 * Parts' reads and writes. Row rules give only the signed-in person's business; the database
 * checks every rule again on save (migration 20261209500000_inventory_phase3).
 * Own tables: inventory_items, inventory_locations, inventory_moves (receive and count only, as
 * the office); own views inventory_item_v1, inventory_job_parts_v1; own functions
 * inventory_allocate, inventory_return, inventory_use. Others' views (docs/DEPENDENCIES.md):
 * jobs_job_v1 (job numbers), foundation_user_v1 (who), foundation_client_v1 (time zone).
 */

export function db() {
  const client = currentClient();
  if (!client) throw new Error("not connected");
  return client;
}

/** The signed-in person: may they change parts and stock (Admin or office)? */
export function useMe(): { userId: string | null; canChange: boolean; isAdmin: boolean; business: string | null } {
  const { state } = useSession();
  if (state.status !== "signed-in") return { userId: null, canChange: false, isAdmin: false, business: null };
  const role = state.me.role;
  return { userId: state.me.userId, canChange: role === "owner" || role === "office", isAdmin: role === "owner", business: state.me.businessName };
}

/**
 * May the signed-in person receive, count and put parts on jobs (foundation_caller_can('stock'),
 * slice 5.1)? Starts from the role (admin or office: the built-in default), then asks the
 * database once. The database checks it again on every save.
 */
export function useCanStock(): boolean {
  return useCan("stock");
}

/** May the signed-in person order, receive and cancel to-buy lines ('buy', slice 5.7)? Same way as useCanStock. */
export function useCanBuy(): boolean {
  return useCan("buy");
}

/** A permission of foundation's list: the role's default (admin, office) until the database answers. */
function useCan(permission: string): boolean {
  const { state } = useSession();
  const signedIn = state.status === "signed-in";
  const role = signedIn ? state.me.role : null;
  const userId = signedIn ? state.me.userId : null;
  const [can, setCan] = useState<boolean | null>(null);
  useEffect(() => {
    let live = true;
    setCan(null);
    if (!userId) return;
    void (async () => {
      try {
        const { data, error } = await db().rpc("foundation_caller_can", { permission });
        if (live && !error && typeof data === "boolean") setCan(data);
      } catch {
        // Not reached: keep the role's answer; the database still decides on save.
      }
    })();
    return () => {
      live = false;
    };
  }, [userId, permission]);
  return can ?? (role === "owner" || role === "office");
}
/**
 * A refused save in the words the person sees: the database's own sentence when it is one of
 * ours, otherwise "We couldn't save the <what>. Try again." with the database's code to copy.
 */
export function saveError(e: { message: string; code?: string } | null, what: string, code: string, screen: string, business: string | null): AppError {
  if (e && isDatabaseMessage(e.message)) return makeError(e.message, `${code}-REFUSED`, screen, business);
  return makeError(`We couldn't save the ${what}. Try again.`, `${code}-${e?.code ?? "FAILED"}`, screen, business);
}

export type Loaded<T> = { status: "loading" } | { status: "failed"; error: AppError } | { status: "ready"; data: T };

/**
 * Loads once (and again on reload()), with the shared "can't reach" error on failure.
 * refresh() reloads quietly: the page stays as it is until the new data is in.
 */
export function useLoad<T>(load: () => Promise<T | null>, code: string, screen: string, notFound: string) {
  const { business } = useMe();
  const [state, setState] = useState<Loaded<T>>({ status: "loading" });
  const latest = useRef(0);
  const run = useCallback(
    async (quiet: boolean) => {
      const n = ++latest.current;
      if (!quiet) setState({ status: "loading" });
      try {
        const data = await load();
        if (n !== latest.current) return;
        if (data === null) setState({ status: "failed", error: makeError(notFound, `${code}-NOT-FOUND`, screen, business) });
        else setState({ status: "ready", data });
      } catch {
        if (n !== latest.current) return;
        setState({ status: "failed", error: makeError(CANT_REACH_MESSAGE, `${code}-LOAD`, screen, business) });
      }
    },
    [load, code, screen, notFound, business],
  );
  useEffect(() => {
    void run(false);
  }, [run]);
  return { state, reload: () => run(false), refresh: () => run(true) };
}

/** Throws the Supabase error, if any, so callers treat both kinds the same way. */
export function must<T>(r: { data: T | null; error: { message: string; code?: string } | null }): T | null {
  if (r.error) throw r.error;
  return r.data;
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

// ---------------------------------------------------------------- reads

export const STOCK_COLUMNS =
  "id, part_number, name, category, unit, cost_cents, price_cents, currency, barcode, reorder_level, archived, location_id, location_name, on_hand, allocated, low, warning";

/** Whether the signed-in person may see part cost ("See part cost"; explore2 #2: the Part form hides Cost when not). */
export async function loadSeesCost(): Promise<boolean> {
  return Boolean(must(await db().rpc("inventory_caller_sees_cost")));
}

/** Every part with its stock per location (inventory_item_v1). */
export async function loadStock(itemId?: string): Promise<StockRow[]> {
  let q = db().from("inventory_item_v1").select(STOCK_COLUMNS);
  if (itemId) q = q.eq("id", itemId);
  return ((must(await q) ?? []) as StockRow[]).map((r) => ({
    ...r,
    reorder_level: Number(r.reorder_level),
    on_hand: Number(r.on_hand),
    allocated: Number(r.allocated),
  }));
}

export type Location = { id: string; name: string; archived: boolean };

export async function loadLocations(): Promise<Location[]> {
  const r = await db().from("inventory_locations").select("id, name, archived").order("name");
  return (must(r) ?? []) as Location[];
}

export const JOB_PART_COLUMNS =
  "job_id, move_id, kind, item_id, part_number, name, unit, qty, price_cents, currency, location_id, location_name, checkin_id, needs_review, at, work_order_id";

/** A job's parts moves (inventory_job_parts_v1), or every job's moves of one part. */
export async function loadJobMoves(by: { jobId?: string; itemId?: string; workOrderId?: string }): Promise<JobMove[]> {
  let q = db().from("inventory_job_parts_v1").select(JOB_PART_COLUMNS).order("at");
  if (by.jobId) q = q.eq("job_id", by.jobId);
  if (by.itemId) q = q.eq("item_id", by.itemId);
  if (by.workOrderId) q = q.eq("work_order_id", by.workOrderId);
  return ((must(await q) ?? []) as JobMove[]).map((m) => ({ ...m, qty: Number(m.qty) }));
}

/** One part's whole history, newest first (inventory_move_v1: own business; price only for who may see it). */
export type Move = {
  id: string;
  kind: string;
  qty: number;
  location_id: string | null;
  job_id: string | null;
  price_cents: number | null;
  reason: string | null;
  needs_review: boolean;
  by_user_id: string | null;
  at: string;
  /** The same on both rows of one Move stock (slice 5.8), else null. */
  transfer_id: string | null;
  /** The production order that took or made this stock (slice 6.3), else null. */
  production_order_no: number | null;
};

export async function loadMoves(itemId: string): Promise<Move[]> {
  const r = await db()
    .from("inventory_move_v1")
    .select("id, kind, qty, location_id, job_id, price_cents, reason, needs_review, by_user_id, at, transfer_id, production_order_no")
    .eq("item_id", itemId)
    .order("at", { ascending: false })
    .order("id");
  return ((must(r) ?? []) as Move[]).map((m) => ({ ...m, qty: Number(m.qty) }));
}

/** Job numbers by id (jobs_job_v1), for the jobs named. */
export async function loadJobNumbers(ids: readonly string[]): Promise<Map<string, { number: number; status: string }>> {
  const unique = [...new Set(ids)];
  if (!unique.length) return new Map();
  const r = await db().from("jobs_job_v1").select("id, number, status").in("id", unique);
  const rows = (must(r) ?? []) as Array<{ id: string; number: number; status: string }>;
  return new Map(rows.map((x) => [x.id, { number: x.number, status: x.status }]));
}

/** People's names by id (foundation_user_v1). */
export async function loadPeople(): Promise<Map<string, string>> {
  const r = await db().from("foundation_user_v1").select("id, full_name");
  const rows = (must(r) ?? []) as Array<{ id: string; full_name: string }>;
  return new Map(rows.map((x) => [x.id, x.full_name]));
}

/** The business's own time zone (foundation_client_v1): dates are the shop's, never the device's. */
export async function loadTimeZone(): Promise<string> {
  const r = await db().from("foundation_client_v1").select("time_zone").maybeSingle();
  const row = must(r) as { time_zone: string } | null;
  if (!row) throw new Error("no business");
  return row.time_zone;
}

/**
 * After a save that took parts out of a location (slice 5.8): "Saved. Count this part: Shop now
 * shows -2 of SK-220." when it went below zero, else null. No location: every location of that part
 * below zero. The save already worked, so a failure here only means no sentence.
 */
export async function shelfWordsAfter(itemId: string, locationId: string | null): Promise<string | null> {
  try {
    const { data, error } = await db().rpc("inventory_shelf_words", { item_id: itemId, location_id: locationId ?? undefined });
    if (error) return null;
    return typeof data === "string" && data ? data : null;
  } catch {
    return null;
  }
}

// ---------------------------------------------------------------- the to-buy list (slice 5.7)

export const BUY_COLUMNS =
  "id, work_order_id, job_id, job_number, work_order_number, work_order_title, item_id, part_number, what, qty, unit, vendor_id, vendor_name, needed_by, note, status, requested_by_name, requested_at, ordered_at, received_at, received_location_name";

/** To-buy lines (inventory_buy_v1): one work order's, or every open line of the business (received ones too with `received`). */
export async function loadBuyLines(by: { workOrderId?: string; open?: boolean; received?: boolean }): Promise<BuyLine[]> {
  let q = db().from("inventory_buy_v1").select(BUY_COLUMNS).order("requested_at").order("id");
  if (by.workOrderId) q = q.eq("work_order_id", by.workOrderId);
  if (by.open) q = q.in("status", by.received ? ["requested", "ordered", "received"] : ["requested", "ordered"]);
  return ((must(await q) ?? []) as BuyLine[]).map((l) => ({ ...l, qty: Number(l.qty) }));
}

/** May the signed-in person ask for things on this work order (on it, or 'jobs')? */
export async function loadCanRequest(workOrderId: string): Promise<boolean> {
  const r = await db().rpc("inventory_buy_can_request", { work_order_id: workOrderId });
  return must(r) === true;
}

export type Vendor = { id: string; name: string; archived: boolean };

/** The business's vendors (customers' customers_vendor_v1), for "Mark ordered". */
export async function loadVendors(): Promise<Vendor[]> {
  const r = await db().from("customers_vendor_v1").select("id, name, archived").order("name");
  return (must(r) ?? []) as Vendor[];
}