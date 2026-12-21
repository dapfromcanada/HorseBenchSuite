import { useCallback, useEffect, useState } from "react";
import { makeError, type AppError } from "@/lib/errors";
import { useSession } from "@/lib/session";
import { CANT_REACH_MESSAGE, currentClient } from "@/lib/supabase";
import { cantChangeWords, isDatabaseMessage, vendorCantChangeWords } from "./rules";

/**
 * Reading and writing customers' own tables from the screens. Row rules give only the signed-in
 * person's business; the database checks every rule again on save.
 */

export type CustomerRow = {
  id: string;
  name: string;
  contact_name: string | null;
  phone: string | null;
  email: string | null;
  notes: string | null;
  archived_at: string | null;
};
export type SiteRow = {
  id: string;
  customer_id: string;
  name: string;
  street: string | null;
  city: string | null;
  province: string | null;
  postal_code: string | null;
  notes: string | null;
  archived_at: string | null;
};
export type EquipmentRow = {
  id: string;
  site_id: string;
  name: string;
  make: string | null;
  model: string | null;
  serial: string | null;
  notes: string | null;
  archived_at: string | null;
};

export const CUSTOMER_COLUMNS = "id, name, contact_name, phone, email, notes, archived_at";
export const SITE_COLUMNS = "id, customer_id, name, street, city, province, postal_code, notes, archived_at";
export const EQUIPMENT_COLUMNS = "id, site_id, name, make, model, serial, notes, archived_at";

/** One job from jobs' view jobs_job_v1 (own business only), for the Jobs tabs. */
export type JobRow = {
  id: string;
  number: number;
  customer_id: string;
  site_id: string;
  equipment_id: string | null;
  job_type_name: string;
  status: string;
  due_on: string | null;
  done_on: string | null;
};
export const JOB_COLUMNS = "id, number, customer_id, site_id, equipment_id, job_type_name, status, due_on, done_on";

export function db() {
  const client = currentClient();
  if (!client) throw new Error("not connected");
  return client;
}

/**
 * Who may add, change, archive, delete and import (Phase 5 slice 5.1): the database's answer to
 * foundation_caller_can('customers'): the person's own switch, else the shop's default for their
 * role, else admin and office yes, tech no. Until it answers (or if it can't), the role decides,
 * as before, so most people see no change. Hiding a button is only for show: the database refuses.
 */
export function useCanChange(): boolean {
  return useCan("customers");
}

/** Who may add, change and archive vendors, and read their account details: `vendors` (5.4). */
export function useCanChangeVendors(): boolean {
  return useCan("vendors");
}

/** foundation_caller_can(permission), with the built-in default (admin and office) until it answers. */
function useCan(permission: "customers" | "vendors"): boolean {
  const { state } = useSession();
  const role = state.status === "signed-in" ? state.me.role : null;
  const [asked, setAsked] = useState<boolean | null>(null);
  useEffect(() => {
    setAsked(null);
    if (!role) return;
    let live = true;
    const client = currentClient();
    if (!client) return;
    client.rpc("foundation_caller_can", { permission }).then(
      ({ data, error }) => {
        if (live && !error && typeof data === "boolean") setAsked(data);
      },
      () => undefined,
    );
    return () => {
      live = false;
    };
  }, [role, permission]);
  return asked ?? (role === "owner" || role === "office");
}

/** The words for someone who can't change vendors (see vendorCantChangeWords). */
export function useVendorCantChangeWords(): string {
  const { state } = useSession();
  return vendorCantChangeWords(state.status === "signed-in" ? state.me.role : null);
}

/** The words for someone who can't change customers (see cantChangeWords). */
export function useCantChangeWords(): string {
  const { state } = useSession();
  return cantChangeWords(state.status === "signed-in" ? state.me.role : null);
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
