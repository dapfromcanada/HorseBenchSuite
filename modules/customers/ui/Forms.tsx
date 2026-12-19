import { useCallback, useEffect, useState } from "react";
import { useNavigate, useParams } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import {
  CUSTOMER_COLUMNS,
  db,
  EQUIPMENT_COLUMNS,
  must,
  saveError,
  SITE_COLUMNS,
  useAskBeforeLeaving,
  useBusiness,
  useCanChange,
  useCantChangeWords,
  useLoad,
  type CustomerRow,
  type EquipmentRow,
  type SiteRow,
} from "./data";
import { paths } from "./paths";
import {
  checkCustomer,
  checkEquipment,
  checkSite,
  customerRow,
  EMPTY_CUSTOMER,
  EMPTY_EQUIPMENT,
  EMPTY_SITE,
  equipmentRow,
  PROVINCES,
  saveProblems,
  siteRow,
  type CustomerFields,
  type EquipmentFields,
  type SiteFields,
} from "./rules";

/**
 * The customer, site and equipment forms (SPEC "Screens": Form layout). Each rule is checked when
 * leaving a field and again on Save (GUI_Standards §10); the database checks them again. "Save"
 * is disabled while saving; the page moves on only after the database confirms the row. Leaving
 * with unsaved changes asks first. A new customer is saved with its first site in one call
 * (customers_add_customer), because a customer needs a site.
 */

type Problems<T> = Partial<Record<keyof T, string | null>>;

function useFields<T extends Record<string, string>>(initial: T, check: (v: T) => Problems<T>) {
  const [saved, setSaved] = useState<T>(initial);
  const [form, setForm] = useState<T>(initial);
  const [touched, setTouched] = useState<Partial<Record<keyof T, boolean>>>({});
  const problems = check(form);
  const dirty = (Object.keys(form) as (keyof T)[]).some((k) => form[k] !== saved[k]);
  useAskBeforeLeaving(dirty);
  // Stable, so a screen can call it from an effect once its row has loaded.
  const reset = useCallback((v: T) => {
    setSaved(v);
    setForm(v);
  }, []);
  return {
    form,
    dirty,
    reset,
    markSaved: () => setSaved(form),
    field: (k: keyof T & string, id: string) => ({
      id,
      value: form[k],
      error: touched[k] ? (problems[k] ?? null) : null,
      onChange: (e: { target: { value: string } }) => setForm((f) => ({ ...f, [k]: e.target.value })),
      onBlur: () => setTouched((t) => ({ ...t, [k]: true })),
    }),
    /**
     * On Save: show every field's problem; the list of them, for the error box. `label` says which
     * record each problem is about when a form has two (Add customer: "Customer: Add a name.").
     */
    checkAll: (label: string | null = null) => {
      setTouched(Object.fromEntries(Object.keys(form).map((k) => [k, true])) as Partial<Record<keyof T, boolean>>);
      return saveProblems([[label, problems]]);
    },
  };
}

function SiteFieldsBlock({ f, prefix }: { f: ReturnType<typeof useFields<SiteFields>>; prefix: string }) {
  return (
    <>
      <Field label="Site name" hint="Where the work happens, e.g. Main barn." {...f.field("name", `${prefix}name`)} />
      <Field label="Street address" autoComplete="street-address" {...f.field("street", `${prefix}street`)} />
      <Field label="City" autoComplete="address-level2" {...f.field("city", `${prefix}city`)} />
      <SelectField
        label="Province or territory"
        placeholder="Choose a province or territory"
        options={PROVINCES.map((p) => ({ value: p.code, label: p.name }))}
        {...f.field("province", `${prefix}province`)}
      />
      <Field label="Postal code" autoComplete="postal-code" hint="Like A1A 1A1." {...f.field("postalCode", `${prefix}postal-code`)} />
      <Field label="Site notes" {...f.field("notes", `${prefix}notes`)} />
    </>
  );
}

function ReadOnlyNotice({ title, testId }: { title: string; testId: string }) {
  const words = useCantChangeWords();
  return (
    <FormPage title={title} testId={testId}>
      <FormMessage>{words}</FormMessage>
    </FormPage>
  );
}

function SaveButtons({ busy, label, onCancel }: { busy: boolean; label: string; onCancel: () => void }) {
  return (
    <>
      <Button variant="neutral" onClick={onCancel} disabled={busy}>
        Cancel
      </Button>
      <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
        {busy ? "Saving…" : label}
      </Button>
    </>
  );
}

/** Runs a save: checks every field, shows problems or the database's refusal, or moves on. */
function useSave(screen: string, code: string) {
  const business = useBusiness();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const run = async (problems: string[], what: string, save: () => Promise<{ message: string; code?: string } | null>) => {
    if (busy) return false;
    setError(null);
    if (problems.length) {
      setError(makeError(`Fix these, then save again: ${problems.join(" ")}`, `${code}-CHECK`, screen, business));
      return false;
    }
    setBusy(true);
    try {
      const e = await save();
      if (e) {
        setError(saveError(e, what, code, screen, business));
        return false;
      }
      return true;
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, `${code}-NETWORK`, screen, business));
      return false;
    } finally {
      setBusy(false);
    }
  };
  return { busy, error, run };
}

// ---------------------------------------------------------------------------------------- customer

export function CustomerForm() {
  const { customerId } = useParams();
  const editing = !!customerId;
  const title = editing ? "Edit customer" : "Add customer";
  const testId = "screen-customer-form";
  const canChange = useCanChange();
  const navigate = useNavigate();
  const customer = useFields<CustomerFields>(EMPTY_CUSTOMER, checkCustomer);
  const site = useFields<SiteFields>(EMPTY_SITE, checkSite);
  const save = useSave(title, "CUST-SAVE");
  const resetCustomer = customer.reset;

  const load = useCallback(async () => {
    if (!customerId) return {} as CustomerRow;
    return must(await db().from("customers").select(CUSTOMER_COLUMNS).eq("id", customerId).maybeSingle()) as CustomerRow | null;
  }, [customerId]);
  const { state, reload } = useLoad(load, "CUST-FORM", title, "We couldn't find that customer.");
  useEffect(() => {
    if (state.status === "ready" && editing) {
      const c = state.data;
      resetCustomer({ name: c.name, contactName: c.contact_name ?? "", phone: c.phone ?? "", email: c.email ?? "", notes: c.notes ?? "" });
    }
  }, [state, editing, resetCustomer]);

  if (!canChange) return <ReadOnlyNotice title={title} testId={testId} />;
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

  const submit = async () => {
    // Adding: the customer and its first site are both on the form, so each problem says which.
    const problems = editing ? customer.checkAll() : [...customer.checkAll("Customer"), ...site.checkAll("Site")];
    let newId = customerId ?? "";
    const ok = await save.run(problems, "customer", async () => {
      const c = customerRow(customer.form);
      if (editing) {
        const { data, error } = await db().from("customers").update(c).eq("id", newId).select("id").maybeSingle();
        return error ?? (data ? null : { message: "not saved" });
      }
      const s = siteRow(site.form);
      const { data, error } = await db().rpc("customers_add_customer", {
        name: c.name,
        contact_name: c.contact_name,
        phone: c.phone,
        email: c.email,
        notes: c.notes,
        site_name: s.name,
        street: s.street,
        city: s.city,
        province: s.province,
        postal_code: s.postal_code,
        site_notes: s.notes,
      });
      if (error) return error;
      newId = data as string;
      return null;
    });
    if (ok) {
      customer.markSaved();
      site.markSaved();
      void navigate(paths.customer(newId));
    }
  };

  return (
    <FormPage
      title={title}
      testId={testId}
      onSubmit={() => void submit()}
      actions={
        <SaveButtons
          busy={save.busy}
          label="Save customer"
          onCancel={() => void navigate(editing ? paths.customer(customerId) : paths.customers())}
        />
      }
    >
      {save.error ? <ErrorBox error={save.error} /> : null}
      <Field label="Customer name" autoComplete="organization" {...customer.field("name", "customer-name")} />
      <Field label="Main contact" autoComplete="name" {...customer.field("contactName", "contact-name")} />
      <Field label="Phone" type="tel" autoComplete="tel" {...customer.field("phone", "phone")} />
      <Field label="Email" type="email" autoComplete="email" {...customer.field("email", "email")} />
      <Field label="Notes" {...customer.field("notes", "notes")} />
      {editing ? null : (
        <>
          <h2 className="m-0 text-section font-semibold text-text">First site</h2>
          <SiteFieldsBlock f={site} prefix="site-" />
        </>
      )}
    </FormPage>
  );
}

// ---------------------------------------------------------------------------------------- site

export function SiteForm() {
  const { customerId, siteId } = useParams();
  const editing = !!siteId;
  const title = editing ? "Edit site" : "Add site";
  const testId = "screen-site-form";
  const canChange = useCanChange();
  const navigate = useNavigate();
  const site = useFields<SiteFields>(EMPTY_SITE, checkSite);
  const save = useSave(title, "CUST-SITE-SAVE");
  const resetSite = site.reset;

  const load = useCallback(async () => {
    if (!siteId) return { customer_id: customerId ?? "" } as SiteRow;
    return must(await db().from("customer_sites").select(SITE_COLUMNS).eq("id", siteId).maybeSingle()) as SiteRow | null;
  }, [siteId, customerId]);
  const { state, reload } = useLoad(load, "CUST-SITE-FORM", title, "We couldn't find that site.");
  useEffect(() => {
    if (state.status === "ready" && editing) {
      const s = state.data;
      resetSite({
        name: s.name,
        street: s.street ?? "",
        city: s.city ?? "",
        province: s.province ?? "",
        postalCode: s.postal_code ?? "",
        notes: s.notes ?? "",
      });
    }
  }, [state, editing, resetSite]);

  if (!canChange) return <ReadOnlyNotice title={title} testId={testId} />;
  if (state.status !== "ready") {
    return (
      <FormPage
        title={title}
        testId={testId}
        actions={state.status === "failed" ? <Button onClick={() => void reload()}>Try again</Button> : undefined}
      >
        {state.status === "failed" ? <ErrorBox error={state.error} /> : <FormMessage>Loading…</FormMessage>}
      </FormPage>
    );
  }
  const owner = state.data.customer_id;

  const submit = async () => {
    let id = siteId ?? "";
    const ok = await save.run(site.checkAll(), "site", async () => {
      const row = siteRow(site.form);
      const q = editing
        ? db().from("customer_sites").update(row).eq("id", id)
        : db().from("customer_sites").insert({ ...row, customer_id: owner });
      const { data, error } = await q.select("id").maybeSingle();
      if (error) return error;
      if (!data) return { message: "not saved" };
      id = (data as { id: string }).id;
      return null;
    });
    if (ok) {
      site.markSaved();
      void navigate(paths.site(id));
    }
  };

  return (
    <FormPage
      title={title}
      testId={testId}
      onSubmit={() => void submit()}
      actions={
        <SaveButtons
          busy={save.busy}
          label="Save site"
          onCancel={() => void navigate(editing ? paths.site(siteId) : paths.customer(owner))}
        />
      }
    >
      {save.error ? <ErrorBox error={save.error} /> : null}
      <SiteFieldsBlock f={site} prefix="site-" />
    </FormPage>
  );
}

// ---------------------------------------------------------------------------------------- equipment

type EquipmentFormData = { machine: EquipmentRow | null; siteId: string; sites: SiteRow[] };

export function EquipmentForm() {
  const { siteId, equipmentId } = useParams();
  const editing = !!equipmentId;
  const title = editing ? "Edit equipment" : "Add equipment";
  const testId = "screen-equipment-form";
  const canChange = useCanChange();
  const navigate = useNavigate();
  const machine = useFields<EquipmentFields>(EMPTY_EQUIPMENT, checkEquipment);
  const save = useSave(title, "CUST-EQUIPMENT-SAVE");
  const resetMachine = machine.reset;

  const load = useCallback(async (): Promise<EquipmentFormData | null> => {
    const client = db();
    let m: EquipmentRow | null = null;
    let at = siteId ?? "";
    if (equipmentId) {
      m = must(await client.from("customer_equipment").select(EQUIPMENT_COLUMNS).eq("id", equipmentId).maybeSingle()) as EquipmentRow | null;
      if (!m) return null;
      at = m.site_id;
    }
    const here = must(await client.from("customer_sites").select(SITE_COLUMNS).eq("id", at).maybeSingle()) as SiteRow | null;
    if (!here) return null;
    // A machine may move only between its customer's sites: offer just those.
    const sites = (must(await client.from("customer_sites").select(SITE_COLUMNS).eq("customer_id", here.customer_id).order("name")) ?? []) as SiteRow[];
    return { machine: m, siteId: at, sites };
  }, [siteId, equipmentId]);
  const { state, reload } = useLoad(load, "CUST-EQUIPMENT-FORM", title, "We couldn't find that equipment or site.");
  useEffect(() => {
    if (state.status !== "ready") return;
    const m = state.data.machine;
    resetMachine({
      name: m?.name ?? "",
      make: m?.make ?? "",
      model: m?.model ?? "",
      serial: m?.serial ?? "",
      notes: m?.notes ?? "",
      siteId: state.data.siteId,
    });
  }, [state, resetMachine]);

  if (!canChange) return <ReadOnlyNotice title={title} testId={testId} />;
  if (state.status !== "ready") {
    return (
      <FormPage
        title={title}
        testId={testId}
        actions={state.status === "failed" ? <Button onClick={() => void reload()}>Try again</Button> : undefined}
      >
        {state.status === "failed" ? <ErrorBox error={state.error} /> : <FormMessage>Loading…</FormMessage>}
      </FormPage>
    );
  }

  const submit = async () => {
    let id = equipmentId ?? "";
    const ok = await save.run(machine.checkAll(), "equipment", async () => {
      const row = { ...equipmentRow(machine.form), site_id: machine.form.siteId };
      const q = editing
        ? db().from("customer_equipment").update(row).eq("id", id)
        : db().from("customer_equipment").insert(row);
      const { data, error } = await q.select("id").maybeSingle();
      if (error) return error;
      if (!data) return { message: "not saved" };
      id = (data as { id: string }).id;
      return null;
    });
    if (ok) {
      machine.markSaved();
      void navigate(paths.equipment(id));
    }
  };

  return (
    <FormPage
      title={title}
      testId={testId}
      onSubmit={() => void submit()}
      actions={
        <SaveButtons
          busy={save.busy}
          label="Save equipment"
          onCancel={() => void navigate(editing ? paths.equipment(equipmentId) : paths.site(state.data.siteId))}
        />
      }
    >
      {save.error ? <ErrorBox error={save.error} /> : null}
      <Field label="Equipment name" hint="e.g. Milk pump #2." {...machine.field("name", "equipment-name")} />
      <Field label="Make" {...machine.field("make", "make")} />
      <Field label="Model" {...machine.field("model", "model")} />
      <Field label="Serial number" {...machine.field("serial", "serial")} />
      <Field label="Notes" {...machine.field("notes", "equipment-notes")} />
      {editing && state.data.sites.length > 1 ? (
        <SelectField
          label="Site"
          placeholder="Choose a site"
          hint="Moving it to another of this customer's sites keeps its history."
          options={state.data.sites.map((s) => ({ value: s.id, label: s.name }))}
          {...machine.field("siteId", "equipment-site")}
        />
      ) : null}
    </FormPage>
  );
}
