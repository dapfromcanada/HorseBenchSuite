import { useCallback, useEffect, useState } from "react";
import { makeError, type AppError } from "@/lib/errors";
import { useSession } from "@/lib/session";
import { CANT_REACH_MESSAGE, currentClient } from "@/lib/supabase";
import { isDatabaseMessage, roleCanBill } from "./rules";

/**
 * Reading money's views and tables from the screens, and other modules through their views
 * (foundation_business_v1, foundation_client_v1, customers_customer_v1, customers_site_v1,
 * jobs_job_v1). Row rules give only the signed-in person's business, and only the office;
 * every write goes through money's database functions, which check every rule again.
 */

export type InvoiceView = {
  id: string;
  number: number | null;
  status: string;
  job_id: string | null;
  job_number: number | null;
  customer_id: string;
  customer_name: string | null;
  issued_on: string | null;
  due_on: string | null;
  tax_name: string;
  tax_rate_percent: number;
  subtotal_cents: number;
  tax_cents: number;
  total_cents: number;
  currency: string;
  paid_cents: number;
  balance_cents: number;
  paid: boolean;
  overdue: boolean;
  void_reason: string | null;
  voided_at: string | null;
  created_at: string;
  // Slice 5.6.
  kind: string;
  percent: number | null;
  sequence: number | null;
  note: string | null;
  is_final: boolean;
};
export const INVOICE_COLUMNS =
  "id, number, status, job_id, job_number, customer_id, customer_name, issued_on, due_on, tax_name, tax_rate_percent, subtotal_cents, tax_cents, total_cents, currency, paid_cents, balance_cents, paid, overdue, void_reason, voided_at, created_at, kind, percent, sequence, note, is_final";

export type LineRow = {
  id: string;
  kind: string;
  description: string;
  qty: number;
  unit_price_cents: number;
  amount_cents: number;
  part_number: string | null;
  position: number;
};
export const LINE_COLUMNS = "id, kind, description, qty, unit_price_cents, amount_cents, part_number, position";

export type PaymentRow = { id: string; amount_cents: number; paid_on: string; method: string; note: string | null };

export type SettingsRow = {
  id: string;
  labour_rate_cents_per_h: number | null;
  currency: string;
  tax_name: string | null;
  tax_rate_percent: number | null;
  payment_terms_days: number | null;
  next_invoice_number: number | null;
};

export type Business = {
  legal_name: string | null;
  street: string | null;
  city: string | null;
  province: string | null;
  postal_code: string | null;
  phone: string | null;
  tax_number: string | null;
  tax_registered: boolean | null;
};

export type Site = { name: string; street: string | null; city: string | null; province: string | null; postal_code: string | null };

export function db() {
  const client = currentClient();
  if (!client) throw new Error("not connected");
  return client;
}

/** Throws the Supabase error, if any, so callers can treat both kinds the same way. */
export function must<T>(r: { data: T | null; error: { message: string; code?: string } | null }): T | null {
  if (r.error) throw r.error;
  return r.data;
}

/** The office: an Admin (role code owner) or office person. Only they see invoices. */
export function useIsOffice(): boolean {
  const { state } = useSession();
  const role = state.status === "signed-in" ? state.me.role : null;
  return role === "owner" || role === "office";
}

/**
 * May the signed-in person work on invoices? foundation_caller_can('billing') (slice 5.1). Starts
 * from the role's built-in default and keeps it if the database can't be asked (offline): the
 * database checks every change again.
 */
export function useCanBill(): boolean {
  const { state } = useSession();
  const role = state.status === "signed-in" ? state.me.role : null;
  const userId = state.status === "signed-in" ? state.me.userId : null;
  const [can, setCan] = useState<{ userId: string; can: boolean } | null>(null);
  useEffect(() => {
    if (!userId) return;
    let live = true;
    void (async () => {
      try {
        const { data, error } = await db().rpc("foundation_caller_can", { permission: "billing" });
        if (live && !error) setCan({ userId, can: data === true });
      } catch {
        // keep the role's default
      }
    })();
    return () => {
      live = false;
    };
  }, [userId]);
  return can && can.userId === userId ? can.can : roleCanBill(role);
}

export function useBusiness(): string | null {
  const { state } = useSession();
  return state.status === "signed-in" ? state.me.businessName : null;
}

/**
 * A refused save in the person's words: the database's own sentence when it is one of the
 * spec's, otherwise plain "couldn't save" words with the database's code to copy.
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

export function networkError(code: string, screen: string, business: string | null): AppError {
  return makeError(CANT_REACH_MESSAGE, `${code}-NETWORK`, screen, business);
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
  return { state, reload: () => run() };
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

/** The browser's title while a print page is open, so Save as PDF suggests that name; then the app's own again. */
export function usePageTitle(title: string) {
  useEffect(() => {
    const before = document.title;
    document.title = title;
    return () => {
      document.title = before;
    };
  }, [title]);
}

/** "2026-12-05" -> "Dec 5, 2026" (a date with no time: never shifted by time zone). */
export function dateWords(day: string | null): string {
  if (!day) return "";
  const [y, m, d] = day.split("-").map(Number);
  if (!y || !m || !d) return day;
  return new Date(Date.UTC(y, m - 1, d)).toLocaleDateString("en-CA", { month: "short", day: "numeric", year: "numeric", timeZone: "UTC" });
}

/** The shop's today as 2026-12-09, in its own time zone (foundation_client_v1.time_zone). */
export async function shopToday(): Promise<string> {
  const r = await db().from("foundation_client_v1").select("time_zone").maybeSingle();
  const zone = ((must(r) as { time_zone: string } | null)?.time_zone ?? "America/Toronto") as string;
  return new Intl.DateTimeFormat("en-CA", { timeZone: zone, year: "numeric", month: "2-digit", day: "2-digit" }).format(new Date());
}

export async function loadInvoice(id: string): Promise<InvoiceView | null> {
  return must(await db().from("money_invoice_v1").select(INVOICE_COLUMNS).eq("id", id).maybeSingle()) as InvoiceView | null;
}

export async function loadLines(invoiceId: string): Promise<LineRow[]> {
  return (must(await db().from("money_invoice_lines").select(LINE_COLUMNS).eq("invoice_id", invoiceId).order("position")) ?? []) as LineRow[];
}

export async function loadBusiness(): Promise<Business | null> {
  return must(
    await db().from("foundation_business_v1").select("legal_name, street, city, province, postal_code, phone, tax_number, tax_registered").maybeSingle(),
  ) as Business | null;
}

/** The business's tax name ("HST"); null when it isn't set up or this person can't read money settings. */
export async function loadTaxName(): Promise<string | null> {
  const row = must(await db().from("money_settings").select("tax_name").maybeSingle()) as { tax_name: string | null } | null;
  return row?.tax_name ?? null;
}

/** The site of an invoice's job (jobs_job_v1, customers_site_v1), or null. */
export async function loadJobSite(jobId: string | null): Promise<Site | null> {
  if (!jobId) return null;
  const j = must(await db().from("jobs_job_v1").select("site_id").eq("id", jobId).maybeSingle()) as { site_id: string } | null;
  if (!j) return null;
  return must(
    await db().from("customers_site_v1").select("name, street, city, province, postal_code").eq("id", j.site_id).maybeSingle(),
  ) as Site | null;
}

/** "120 Riverbend Rd, Cambridge, ON N1R 0A1" from the parts that are filled in. */
export function addressWords(a: { street: string | null; city: string | null; province: string | null; postal_code: string | null }): string {
  const place = [a.province, a.postal_code].filter(Boolean).join(" ");
  return [a.street, a.city, place].filter((x) => x && x.trim()).join(", ");
}
