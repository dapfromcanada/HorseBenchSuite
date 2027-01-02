import { useCallback, useEffect, useRef, useState } from "react";
import { makeError, type AppError } from "@/lib/errors";
import { useSession } from "@/lib/session";
import { CANT_REACH_MESSAGE, currentClient } from "@/lib/supabase";
import { isDatabaseMessage, type BomLine, type OrderStatus, type PartInfo, type Product } from "./rules";

/**
 * Manufacturing's reads and writes. Row rules give only the signed-in person's business; the
 * database checks every rule again on save (migration 20261231174500_manufacturing_slice_6_3).
 * Own tables: mfg_products, mfg_bom_lines, mfg_routing_steps, mfg_orders (written directly, under
 * the row rules); own views mfg_orders_v1 and mfg_order_steps_v1 (a certification gap by name only for an admin,
 * the person, or the certifications switch); own functions
 * mfg_material_check, mfg_start_order, mfg_finish_order, mfg_cancel_order, mfg_mark_step_done.
 * Others' views (docs/DEPENDENCIES.md): inventory_item_v1 (parts), people_certification_kind_v1
 * (certifications), jobs_job_v1 (jobs), foundation_person_name_v1 (who did a step).
 */

export function db() {
  const client = currentClient();
  if (!client) throw new Error("not connected");
  return client;
}

export function useMe(): { userId: string | null; business: string | null; role: string | null } {
  const { state } = useSession();
  if (state.status !== "signed-in") return { userId: null, business: null, role: null };
  return { userId: state.me.userId, business: state.me.businessName, role: state.me.role };
}

/**
 * May the signed-in person plan production (foundation_caller_can('manufacturing'))? Starts from
 * the role (admin or office: the built-in default), then asks the database once. The database
 * checks it again on every save; the screens only hide buttons.
 */
export function useCanPlan(): boolean {
  const { userId, role } = useMe();
  const [can, setCan] = useState<boolean | null>(null);
  useEffect(() => {
    let live = true;
    setCan(null);
    if (!userId) return;
    void (async () => {
      try {
        const { data, error } = await db().rpc("foundation_caller_can", { permission: "manufacturing" });
        if (live && !error && typeof data === "boolean") setCan(data);
      } catch {
        // Not reached: keep the role's answer; the database still decides on save.
      }
    })();
    return () => {
      live = false;
    };
  }, [userId]);
  return can ?? (role === "owner" || role === "office");
}

/** A refused save in the person's words: the database's own sentence, else "We couldn't ...". */
export function saveError(e: { message: string; code?: string } | null, what: string, code: string, screen: string, business: string | null): AppError {
  if (e && isDatabaseMessage(e.message)) return makeError(e.message, `${code}-REFUSED`, screen, business);
  return makeError(`We couldn't save the ${what}. Try again.`, `${code}-${e?.code ?? "FAILED"}`, screen, business);
}

export type Loaded<T> = { status: "loading" } | { status: "failed"; error: AppError } | { status: "ready"; data: T };

/** Loads once (and again on reload()); refresh() reloads quietly. */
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

/** Throws the Supabase error, if any. */
export function must<T>(r: { data: T | null; error: { message: string; code?: string } | null }): T | null {
  if (r.error) throw r.error;
  return r.data;
}

/** Asks before closing or reloading the tab while a form has unsaved changes. */
export function useAskBeforeLeaving(dirty: boolean) {
  useEffect(() => {
    if (!dirty) return;
    const ask = (e: BeforeUnloadEvent) => e.preventDefault();
    window.addEventListener("beforeunload", ask);
    return () => window.removeEventListener("beforeunload", ask);
  }, [dirty]);
}

export type Step = {
  id: string;
  product_id: string;
  position: number;
  name: string;
  setup_minutes: number;
  run_minutes_each: number;
  cert_type_id: string | null;
};

export type OrderRow = {
  id: string;
  number: number;
  product_id: string;
  product_part_number: string | null;
  product_name: string | null;
  qty: number;
  status: OrderStatus;
  due_on: string | null;
  job_id: string | null;
  job_number: number | null;
  started_at: string | null;
  done_at: string | null;
  created_at: string;
  short_parts: number | null;
};

export type CheckRow = { part_id: string; part_number: string; part_name: string; unit: string; needed: number; in_stock: number; short: number };
export type OrderStepRow = { id: string; step_id: string; person_id: string | null; done_at: string | null; warnings: string[] };
export type CertKind = { id: string; name: string; archived: boolean };
export type JobPick = { id: string; number: number; status: string };

/** Every part of the business, once each (inventory_item_v1 has a row per location). */
export async function loadParts(): Promise<PartInfo[]> {
  const rows = must(await db().from("inventory_item_v1").select("id, part_number, name, unit, archived")) as PartInfo[] | null;
  const seen = new Map<string, PartInfo>();
  for (const r of rows ?? []) if (!seen.has(r.id)) seen.set(r.id, r);
  return [...seen.values()].sort((a, b) => a.part_number.localeCompare(b.part_number));
}

export type Planning = { products: Product[]; lines: BomLine[]; steps: Step[]; parts: PartInfo[]; orders: OrderRow[] };

export async function loadPlanning(): Promise<Planning> {
  const [products, lines, steps, parts, orders] = await Promise.all([
    db().from("mfg_products").select("id, part_id, archived_at, notes"),
    db().from("mfg_bom_lines").select("id, product_id, part_id, qty, position"),
    db().from("mfg_routing_steps").select("id, product_id, position, name, setup_minutes, run_minutes_each, cert_type_id"),
    loadParts(),
    loadOrders(),
  ]);
  return {
    products: (must(products) ?? []) as Product[],
    lines: ((must(lines) ?? []) as BomLine[]).map((l) => ({ ...l, qty: Number(l.qty) })),
    steps: ((must(steps) ?? []) as Step[]).map((s) => ({ ...s, run_minutes_each: Number(s.run_minutes_each) })),
    parts,
    orders,
  };
}

export async function loadOrders(): Promise<OrderRow[]> {
  const rows = must(await db().from("mfg_orders_v1").select("*").order("number", { ascending: false })) as OrderRow[] | null;
  return (rows ?? []).map((r) => ({ ...r, qty: Number(r.qty) }));
}

export async function loadCertKinds(): Promise<CertKind[]> {
  const rows = must(await db().from("people_certification_kind_v1").select("id, name, archived").order("name")) as CertKind[] | null;
  return rows ?? [];
}

export async function loadOpenJobs(): Promise<JobPick[]> {
  const rows = must(
    await db().from("jobs_job_v1").select("id, number, status").in("status", ["open", "scheduled", "checked_out"]).order("number", { ascending: false }),
  ) as JobPick[] | null;
  return rows ?? [];
}

export type OrderDetail = {
  order: OrderRow;
  check: CheckRow[];
  steps: (OrderStepRow & { name: string; position: number; cert: string | null; personName: string | null })[];
};

export async function loadOrder(id: string): Promise<OrderDetail | null> {
  const order = must(await db().from("mfg_orders_v1").select("*").eq("id", id).maybeSingle()) as OrderRow | null;
  if (!order) return null;
  const [check, steps, routing, names, kinds] = await Promise.all([
    db().rpc("mfg_material_check", { order_id: id }),
    db().from("mfg_order_steps_v1").select("id, step_id, person_id, done_at, warnings").eq("order_id", id),
    db().from("mfg_routing_steps").select("id, position, name, cert_type_id").eq("product_id", order.product_id),
    db().from("foundation_person_name_v1").select("user_id, full_name"),
    loadCertKinds(),
  ]);
  const byStep = new Map(((must(routing) ?? []) as { id: string; position: number; name: string; cert_type_id: string | null }[]).map((s) => [s.id, s]));
  const nameOf = new Map(((must(names) ?? []) as { user_id: string; full_name: string }[]).map((n) => [n.user_id, n.full_name]));
  const certOf = new Map(kinds.map((k) => [k.id, k.name]));
  const rows = ((must(steps) ?? []) as OrderStepRow[]).map((s) => {
    const r = byStep.get(s.step_id);
    return {
      ...s,
      warnings: Array.isArray(s.warnings) ? s.warnings : [],
      name: r?.name ?? "",
      position: r?.position ?? 0,
      cert: r?.cert_type_id ? (certOf.get(r.cert_type_id) ?? null) : null,
      personName: s.person_id ? (nameOf.get(s.person_id) ?? null) : null,
    };
  });
  rows.sort((a, b) => a.position - b.position);
  return {
    order: { ...order, qty: Number(order.qty) },
    check: ((must(check) ?? []) as CheckRow[]).map((c) => ({ ...c, needed: Number(c.needed), in_stock: Number(c.in_stock), short: Number(c.short) })),
    steps: rows,
  };
}
