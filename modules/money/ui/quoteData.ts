import { useEffect, useState } from "react";
import { useSession } from "@/lib/session";
import { db, must } from "./data";

/**
 * Quotes and change orders (slice 5.5): reading and writing from the screens. Drafts are written
 * directly (row rules: `quotes`, own business, still a draft); approving, the customer's answer,
 * Make job and Copy go through money's functions. The database checks every rule again.
 */

export type QuoteView = {
  id: string;
  number: number;
  label: string;
  status: string;
  style: string;
  title: string;
  customer_id: string | null;
  customer_name: string | null;
  site_id: string | null;
  equipment_id: string | null;
  job_type_id: string | null;
  hourly_rate_cents: number | null;
  estimate_cents: number | null;
  total_cents: number;
  currency: string;
  good_until: string | null;
  notes: string | null;
  answer_by_name: string | null;
  answered_on: string | null;
  answer_how: string | null;
  approved_at: string | null;
  job_id: string | null;
  job_number: number | null;
  copied_from: string | null;
  warning: string | null;
  created_at: string;
};
export const QUOTE_COLUMNS =
  "id, number, label, status, style, title, customer_id, customer_name, site_id, equipment_id, job_type_id, hourly_rate_cents, estimate_cents, total_cents, currency, good_until, notes, answer_by_name, answered_on, answer_how, approved_at, job_id, job_number, copied_from, warning, created_at";

export type ChangeOrderView = {
  id: string;
  job_id: string;
  number: number;
  label: string;
  title: string;
  reason: string | null;
  status: string;
  total_cents: number;
  currency: string;
  good_until: string | null;
  answer_by_name: string | null;
  answered_on: string | null;
  answer_how: string | null;
  warning: string | null;
  created_at: string;
};
export const CHANGE_ORDER_COLUMNS =
  "id, job_id, number, label, title, reason, status, total_cents, currency, good_until, answer_by_name, answered_on, answer_how, warning, created_at";

export type QuoteLineRow = {
  id: string;
  kind: string;
  description: string;
  qty: number;
  unit_price_cents: number;
  amount_cents: number;
  vendor_id: string | null;
  planned_work_order_id: string | null;
  position: number;
};
export const QUOTE_LINE_COLUMNS = "id, kind, description, qty, unit_price_cents, amount_cents, vendor_id, planned_work_order_id, position";

export type PlannedRow = { id: string; title: string; kind: string; vendor_id: string | null; position: number; work_order_id: string | null };
export const PLANNED_COLUMNS = "id, title, kind, vendor_id, position, work_order_id";

export type QuoteDocRow = { id: string; file_name: string; storage_path: string; uploaded_at: string };

/** Which parent: a quote or a change order. */
export type Parent = { kind: "quote"; id: string } | { kind: "change_order"; id: string };
export const parentColumn = (p: Parent) => (p.kind === "quote" ? "quote_id" : "change_order_id");

export type Pick = { id: string; name: string };

export async function loadQuote(id: string): Promise<QuoteView | null> {
  return must(await db().from("money_quote_v1").select(QUOTE_COLUMNS).eq("id", id).maybeSingle()) as QuoteView | null;
}

export async function loadChangeOrder(id: string): Promise<ChangeOrderView | null> {
  return must(await db().from("money_change_order_v1").select(CHANGE_ORDER_COLUMNS).eq("id", id).maybeSingle()) as ChangeOrderView | null;
}

/** A job's number, or null when it can't be read (the page still opens). */
export async function loadJobNumber(jobId: string): Promise<number | null> {
  const { data } = await db().from("jobs_job_v1").select("number").eq("id", jobId).maybeSingle();
  return (data as { number: number } | null)?.number ?? null;
}

/** Lines, expected work orders and documents of a quote or change order, in order. */
export async function loadParts(p: Parent): Promise<{ lines: QuoteLineRow[]; planned: PlannedRow[]; docs: QuoteDocRow[] }> {
  const col = parentColumn(p);
  const [lines, planned, docs] = await Promise.all([
    db().from("money_quote_lines").select(QUOTE_LINE_COLUMNS).eq(col, p.id).order("position").order("created_at"),
    db().from("money_planned_work_orders").select(PLANNED_COLUMNS).eq(col, p.id).order("position").order("created_at"),
    db().from("money_quote_documents").select("id, file_name, storage_path, uploaded_at").eq(col, p.id).order("uploaded_at"),
  ]);
  return {
    lines: (must(lines) ?? []) as QuoteLineRow[],
    planned: (must(planned) ?? []) as PlannedRow[],
    docs: (must(docs) ?? []) as QuoteDocRow[],
  };
}

/** The pickers: customers, a customer's sites, a site's machines, job types, vendors (own business). */
export async function loadCustomers(): Promise<Pick[]> {
  const rows = (must(await db().from("customers_customer_v1").select("id, name, archived").order("name")) ?? []) as Array<Pick & { archived: boolean }>;
  return rows.filter((r) => !r.archived);
}
export async function loadSites(customerId: string): Promise<Pick[]> {
  const rows = (must(await db().from("customers_site_v1").select("id, name, archived").eq("customer_id", customerId).order("name")) ?? []) as Array<Pick & { archived: boolean }>;
  return rows.filter((r) => !r.archived);
}
export async function loadMachines(siteId: string): Promise<Pick[]> {
  const rows = (must(await db().from("customers_equipment_v1").select("id, name, archived").eq("site_id", siteId).order("name")) ?? []) as Array<Pick & { archived: boolean }>;
  return rows.filter((r) => !r.archived);
}
export async function loadJobTypes(): Promise<Pick[]> {
  const rows = (must(await db().from("jobs_job_type_v1").select("id, name, archived").order("name")) ?? []) as Array<Pick & { archived: boolean }>;
  return rows.filter((r) => !r.archived);
}
export async function loadVendors(): Promise<Pick[]> {
  const rows = (must(await db().from("customers_vendor_v1").select("id, name, archived").order("name")) ?? []) as Array<Pick & { archived: boolean }>;
  return rows.filter((r) => !r.archived);
}

/** Every name the quote page shows, by id (customer, site, machine, job type, vendors). */
export async function loadNames(): Promise<Record<string, string>> {
  const [c, s, e, t, v] = await Promise.all([
    db().from("customers_customer_v1").select("id, name"),
    db().from("customers_site_v1").select("id, name"),
    db().from("customers_equipment_v1").select("id, name"),
    db().from("jobs_job_type_v1").select("id, name"),
    db().from("customers_vendor_v1").select("id, name"),
  ]);
  const out: Record<string, string> = {};
  for (const r of [c, s, e, t, v]) for (const x of (must(r) ?? []) as Pick[]) out[x.id] = x.name;
  return out;
}

/** Puts a file in the business's folder for the quote or change order, then saves its row. */
export async function addQuoteDocument(p: Parent, file: File): Promise<void> {
  const m = /\.(pdf|jpe?g|png)$/i.exec(file.name);
  const byType: Record<string, string> = { "application/pdf": "pdf", "image/jpeg": "jpg", "image/png": "png" };
  const ext = byType[file.type] ?? (m?.[1]?.toLowerCase() === "jpeg" ? "jpg" : m?.[1]?.toLowerCase()) ?? "bin";
  const table = p.kind === "quote" ? "money_quotes" : "money_change_orders";
  const owner = must(await db().from(table).select("client_id").eq("id", p.id).maybeSingle()) as { client_id: string } | null;
  if (!owner) throw new Error("This record belongs to another business.");
  const path = `${owner.client_id}/${p.id}/${crypto.randomUUID()}.${ext}`;
  const type = ext === "pdf" ? "application/pdf" : ext === "png" ? "image/png" : "image/jpeg";
  const up = await db().storage.from("quote-documents").upload(path, file, { contentType: type, upsert: false });
  if (up.error) throw up.error;
  const { error } = await db().from("money_quote_documents").insert({ [parentColumn(p)]: p.id, file_name: file.name, storage_path: path });
  if (error) throw error;
}

export async function quoteDocumentLink(path: string): Promise<string | null> {
  const { data, error } = await db().storage.from("quote-documents").createSignedUrl(path, 3600);
  return error ? null : data.signedUrl;
}

/**
 * May the signed-in person do this? foundation_caller_can(permission). Starts from the role's
 * built-in default (quotes: admin and office; approve_quotes: admin) and keeps it when offline.
 */
function usePermission(permission: "quotes" | "approve_quotes" | "see_cost"): boolean {
  const { state } = useSession();
  const role = state.status === "signed-in" ? state.me.role : null;
  const userId = state.status === "signed-in" ? state.me.userId : null;
  const [can, setCan] = useState<{ userId: string; can: boolean } | null>(null);
  useEffect(() => {
    if (!userId) return;
    let live = true;
    void (async () => {
      try {
        const { data, error } = await db().rpc("foundation_caller_can", { permission });
        if (live && !error) setCan({ userId, can: data === true });
      } catch {
        // keep the role's default
      }
    })();
    return () => {
      live = false;
    };
  }, [userId, permission]);
  const fallback = permission === "approve_quotes" ? role === "owner" : role === "owner" || role === "office";
  return can && can.userId === userId ? can.can : fallback;
}

export const useCanQuote = () => usePermission("quotes");
export const useCanApproveQuotes = () => usePermission("approve_quotes");
/** Slice 5.6: actual outside costs and part cost (admin and office by default). */
export const useCanSeeCost = () => usePermission("see_cost");

/** A yes/no the database answers for the signed-in person's business; null until it does. */
function useAsk(fn: "money_quotes_required" | "jobs_work_orders_on"): boolean | null {
  const { state } = useSession();
  const userId = state.status === "signed-in" ? state.me.userId : null;
  const [v, setV] = useState<boolean | null>(null);
  useEffect(() => {
    if (!userId) return;
    let live = true;
    void (async () => {
      try {
        const { data, error } = await db().rpc(fn);
        if (live && !error) setV(data === true);
      } catch {
        // unknown
      }
    })();
    return () => {
      live = false;
    };
  }, [userId, fn]);
  return v;
}

/** "Quotes required" (Money settings). Off: quotes and change orders show nowhere. */
export const useQuotesRequired = () => useAsk("money_quotes_required");
/** jobs' 5.2 setting. Off: no expected work orders. */
export const useWorkOrdersOn = () => useAsk("jobs_work_orders_on");
