import { useCallback, useEffect, useMemo, useState } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { CheckboxField, SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { ListCard, ListCards, ListCell, ListPage, ListTable } from "@/components/app/ListPage";
import { SearchRow } from "@/components/app/SearchRow";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE, currentClient } from "@/lib/supabase";
import { db, must, saveError, useAskBeforeLeaving, useBusiness, useCanChangeVendors, useLoad, useVendorCantChangeWords } from "./data";
import { Note } from "./parts";
import { paths } from "./paths";
import {
  checkVendor,
  EMPTY_VENDOR,
  kindLabel,
  PROVINCES,
  saveProblems,
  VENDOR_KINDS,
  vendorRow,
  type VendorFields,
} from "./rules";

/**
 * Settings, Vendors (Phase 5 slice 5.4; SPEC "Slice 5.4"): the outside businesses a shop hires for
 * outside work orders. A list with a search box and "Show archived"; "Add vendor" and each
 * vendor's form for someone with `vendors` (admin and office by default). Archive, not delete.
 * Everyone in the shop reads names and contact details; account number and payment terms show
 * only with `vendors` (they come from customers_vendor_private()). Hidden when work orders are off
 * (jobs_work_orders_on): nothing uses vendors then. The database is the real lock.
 */

const LIST = "Vendors";
export const VENDORS_EMPTY = "No vendors yet. Add the businesses you hire for outside work: the concrete company, the crane rental, the engineer.";
export const VENDORS_OFF = "Vendors are for outside work orders. Turn on work orders to use them.";

export const VENDOR_COLUMNS = "id, name, kind, contact_name, phone, email, street, city, province, postal_code, archived_at";

export type VendorRow = {
  id: string;
  name: string;
  kind: string;
  contact_name: string | null;
  phone: string | null;
  email: string | null;
  street: string | null;
  city: string | null;
  province: string | null;
  postal_code: string | null;
  archived_at: string | null;
};
type Private = { id: string; account_number: string | null; payment_terms: string | null; notes: string | null };

/** Are work orders on for this business (jobs_work_orders_on; on by default)? null until known. */
export async function vendorsShown(): Promise<boolean> {
  const client = currentClient();
  if (!client) return true;
  const { data, error } = await client.rpc("jobs_work_orders_on");
  return error || typeof data !== "boolean" ? true : data;
}

function useVendorsShown(): boolean | null {
  const [shown, setShown] = useState<boolean | null>(null);
  useEffect(() => {
    let live = true;
    vendorsShown().then(
      (v) => live && setShown(v),
      () => live && setShown(true),
    );
    return () => {
      live = false;
    };
  }, []);
  return shown;
}

async function loadPrivate(): Promise<Map<string, Private>> {
  const rows = (must(await db().rpc("customers_vendor_private")) ?? []) as Private[];
  return new Map(rows.map((r) => [r.id, r]));
}

// ---------------------------------------------------------------------------------------- the list

type ListRow = VendorRow & { account: string | null; terms: string | null; search: string };

export function VendorsList() {
  const canChange = useCanChangeVendors();
  const shown = useVendorsShown();
  const navigate = useNavigate();
  const [search, setSearch] = useState("");
  const [showArchived, setShowArchived] = useState(false);

  const load = useCallback(async (): Promise<ListRow[]> => {
    const vendors = (must(await db().from("vendors").select(VENDOR_COLUMNS).order("name")) ?? []) as VendorRow[];
    const extra = canChange ? await loadPrivate() : new Map<string, Private>();
    return vendors.map((v) => ({
      ...v,
      account: extra.get(v.id)?.account_number ?? null,
      terms: extra.get(v.id)?.payment_terms ?? null,
      search: [v.name, kindLabel(v.kind), v.contact_name, v.phone, v.email, v.city].join("\n").toLowerCase(),
    }));
  }, [canChange]);
  const { state, reload } = useLoad(load, "VEND-LIST", LIST, "We couldn't find your vendors.");

  const rows = useMemo(() => {
    if (state.status !== "ready") return [];
    const words = search.trim().toLowerCase();
    return state.data.filter((r) => (showArchived || !r.archived_at) && (!words || r.search.includes(words)));
  }, [state, search, showArchived]);

  if (shown === false) {
    return <ListPage title={LIST} testId="screen-vendors" table={null} cards={null} empty={<Note testId="vendors-off">{VENDORS_OFF}</Note>} />;
  }

  const actions = canChange ? (
    <Button variant="main" onClick={() => void navigate(paths.addVendor())}>
      Add vendor
    </Button>
  ) : null;

  if (state.status !== "ready") {
    return (
      <ListPage
        title={LIST}
        testId="screen-vendors"
        actions={state.status === "failed" ? <Button onClick={() => void reload()}>Try again</Button> : actions}
        table={null}
        cards={null}
        empty={state.status === "failed" ? <ErrorBox error={state.error} /> : <Note>Loading…</Note>}
      />
    );
  }

  const badge = (r: ListRow) => (r.archived_at ? <StatusBadge tone="neutral" label="Archived" /> : null);
  const name = (r: ListRow) =>
    canChange ? (
      <Link to={paths.vendor(r.id)} className="text-text underline underline-offset-4 wrap-anywhere">
        {r.name}
      </Link>
    ) : (
      <span className="wrap-anywhere">{r.name}</span>
    );
  const nothing =
    state.data.length === 0 ? (
      <Note testId="vendors-empty">{canChange ? VENDORS_EMPTY : "No vendors yet."}</Note>
    ) : rows.length === 0 ? (
      <Note>No vendors match. Try other words, or tick "Show archived".</Note>
    ) : undefined;
  const head = ["Name", "Kind", "Status", "Contact", "Phone", ...(canChange ? ["Account number", "Payment terms"] : [])];

  return (
    <ListPage
      title={LIST}
      testId="screen-vendors"
      actions={actions}
      // The search row goes in `search`, not `intro`: ListPage puts the intro in a <p>, and a search
      // box is a block (React: "<div> cannot be a descendant of <p>"; exploratory pass 2026-12-27 #14).
      search={
        state.data.length > 0 ? (
          <SearchRow value={search} onChange={setSearch} label="Search by name, kind, contact, phone or city">
            <CheckboxField
              id="show-archived-vendors"
              label="Show archived"
              checked={showArchived}
              onChange={(e) => setShowArchived(e.target.checked)}
            />
          </SearchRow>
        ) : undefined
      }
      empty={nothing}
      table={
        <ListTable head={head}>
          {rows.map((r) => (
            <tr key={r.id} data-testid="vendor-row">
              <ListCell>{name(r)}</ListCell>
              <ListCell>{kindLabel(r.kind)}</ListCell>
              <ListCell>{badge(r)}</ListCell>
              <ListCell>{r.contact_name}</ListCell>
              <ListCell>{r.phone}</ListCell>
              {canChange ? (
                <>
                  <ListCell>{r.account}</ListCell>
                  <ListCell>{r.terms}</ListCell>
                </>
              ) : null}
            </tr>
          ))}
        </ListTable>
      }
      cards={
        <ListCards>
          {rows.map((r) => (
            <ListCard
              key={r.id}
              testId="vendor-card"
              title={name(r)}
              badge={badge(r)}
              facts={[kindLabel(r.kind), r.contact_name, r.phone].filter(Boolean).join(" · ")}
            />
          ))}
        </ListCards>
      }
    />
  );
}

// ---------------------------------------------------------------------------------------- the form

export function VendorForm() {
  const { vendorId } = useParams();
  const editing = !!vendorId;
  const title = editing ? "Edit vendor" : "Add vendor";
  const testId = "screen-vendor-form";
  const canChange = useCanChangeVendors();
  const cantChange = useVendorCantChangeWords();
  const business = useBusiness();
  const navigate = useNavigate();

  const [saved, setSaved] = useState<VendorFields>(EMPTY_VENDOR);
  const [form, setForm] = useState<VendorFields>(EMPTY_VENDOR);
  const [touched, setTouched] = useState<Partial<Record<keyof VendorFields, boolean>>>({});
  const [archived, setArchived] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const problems = checkVendor(form);
  const dirty = (Object.keys(form) as (keyof VendorFields)[]).some((k) => form[k] !== saved[k]);
  useAskBeforeLeaving(dirty);

  const load = useCallback(async () => {
    if (!vendorId) return {} as VendorRow & Partial<Private>;
    const v = must(await db().from("vendors").select(VENDOR_COLUMNS).eq("id", vendorId).maybeSingle()) as VendorRow | null;
    if (!v) return null;
    const extra = (await loadPrivate()).get(v.id);
    return { ...v, ...extra };
  }, [vendorId]);
  const { state, reload } = useLoad(load, "VEND-FORM", title, "We couldn't find that vendor.");
  useEffect(() => {
    if (state.status !== "ready" || !editing) return;
    const v = state.data;
    const f: VendorFields = {
      name: v.name,
      kind: v.kind,
      contactName: v.contact_name ?? "",
      phone: v.phone ?? "",
      email: v.email ?? "",
      street: v.street ?? "",
      city: v.city ?? "",
      province: v.province ?? "",
      postalCode: v.postal_code ?? "",
      accountNumber: v.account_number ?? "",
      paymentTerms: v.payment_terms ?? "",
      notes: v.notes ?? "",
    };
    setSaved(f);
    setForm(f);
    setArchived(!!v.archived_at);
  }, [state, editing]);

  if (!canChange) {
    return (
      <FormPage title={title} testId={testId}>
        <FormMessage>{cantChange}</FormMessage>
      </FormPage>
    );
  }
  if (state.status === "failed") {
    return (
      <FormPage title={title} testId={testId} actions={<Button onClick={() => void reload()}>Try again</Button>}>
        <ErrorBox error={state.error} />
      </FormPage>
    );
  }
  if (state.status === "loading") {
    return (
      <FormPage title={title} testId={testId}>
        <FormMessage>Loading…</FormMessage>
      </FormPage>
    );
  }

  const field = (k: keyof VendorFields, id: string) => ({
    id,
    value: form[k],
    error: touched[k] ? (problems[k] ?? null) : null,
    onChange: (e: { target: { value: string } }) => setForm((f) => ({ ...f, [k]: e.target.value })),
    onBlur: () => setTouched((t) => ({ ...t, [k]: true })),
  });

  const write = async (code: string, change: () => PromiseLike<{ data: unknown; error: { message: string; code?: string } | null }>) => {
    if (busy) return false;
    setBusy(true);
    setError(null);
    try {
      const { data, error: e } = await change();
      if (e || !data) {
        setError(saveError(e, "vendor", code, title, business));
        return false;
      }
      return true;
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, `VEND-NETWORK`, title, business));
      return false;
    } finally {
      setBusy(false);
    }
  };

  const submit = async () => {
    setTouched(Object.fromEntries(Object.keys(form).map((k) => [k, true])));
    const list = saveProblems([[null, problems]]);
    if (list.length) {
      setError(makeError(`Fix these, then save again: ${list.join(" ")}`, "VEND-SAVE-CHECK", title, business));
      return;
    }
    const row = vendorRow(form, true);
    const ok = await write("VEND-SAVE", () =>
      editing
        ? db().from("vendors").update(row).eq("id", vendorId).select("id").maybeSingle()
        : db().from("vendors").insert(row).select("id").maybeSingle(),
    );
    if (ok) {
      setSaved(form);
      void navigate(paths.vendors());
    }
  };

  const archive = async (on: boolean) => {
    const ok = await write("VEND-ARCHIVE", () =>
      db()
        .from("vendors")
        .update({ archived_at: on ? new Date().toISOString() : null })
        .eq("id", vendorId)
        .select("id")
        .maybeSingle(),
    );
    if (ok) setArchived(on);
  };

  return (
    <FormPage
      title={title}
      testId={testId}
      onSubmit={() => void submit()}
      actions={
        <>
          {editing ? (
            <Button variant="neutral" onClick={() => void archive(!archived)} disabled={busy}>
              {archived ? "Bring back" : "Archive vendor"}
            </Button>
          ) : null}
          <Button variant="neutral" onClick={() => void navigate(paths.vendors())} disabled={busy}>
            Cancel
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
            {busy ? "Saving…" : "Save vendor"}
          </Button>
        </>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      {archived ? <FormMessage>This vendor is archived: it can't be picked for new work.</FormMessage> : null}
      <Field label="Vendor name" autoComplete="organization" {...field("name", "vendor-name")} />
      <SelectField
        label="Kind"
        placeholder="Choose a kind"
        options={VENDOR_KINDS.map((k) => ({ value: k.value, label: k.label }))}
        {...field("kind", "vendor-kind")}
      />
      <Field label="Contact name" autoComplete="name" {...field("contactName", "vendor-contact")} />
      <Field label="Phone" type="tel" autoComplete="tel" {...field("phone", "vendor-phone")} />
      <Field label="Email" type="email" autoComplete="email" {...field("email", "vendor-email")} />
      <Field label="Street address" autoComplete="street-address" {...field("street", "vendor-street")} />
      <Field label="City" autoComplete="address-level2" {...field("city", "vendor-city")} />
      <SelectField
        label="Province or territory"
        placeholder="Choose a province or territory"
        options={PROVINCES.map((p) => ({ value: p.code, label: p.name }))}
        {...field("province", "vendor-province")}
      />
      <Field label="Postal code" autoComplete="postal-code" hint="Like A1A 1A1." {...field("postalCode", "vendor-postal-code")} />
      <Field label="Account number" hint="Your account with this vendor." {...field("accountNumber", "vendor-account")} />
      <Field label="Payment terms" hint="For example, Net 30." {...field("paymentTerms", "vendor-terms")} />
      <Field label="Notes" {...field("notes", "vendor-notes")} />
    </FormPage>
  );
}
