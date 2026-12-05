import { useCallback, useEffect, useState } from "react";
import { CheckboxField, SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { useSession } from "@/lib/session";
import { CANT_REACH_MESSAGE, currentClient } from "@/lib/supabase";
import {
  checkAll,
  checkField,
  DATABASE_MESSAGES,
  EMPTY,
  FIELDS,
  fromRow,
  PROVINCES,
  sameDetails,
  toRow,
  type ClientRow,
  type Details,
  type FieldName,
} from "./businessDetailsRules";

const SCREEN = "Business details";
export const ADMIN_ONLY = "Only an admin can change business details. Ask your admin.";
export const SAVED = "Saved.";
const COLUMNS = "id, legal_name, street, city, province, postal_code, phone, tax_number, tax_registered";

type Loaded = { status: "loading" } | { status: "failed"; error: AppError } | { status: "ready"; id: string };

/**
 * Business details (modules/foundation/SPEC.md, "Foundation's own screen"; foundation's setup
 * step, docs/CONTRACTS.md §9). Form layout. Admin only (role code `owner`; people only ever see
 * "Admin"). Each field is checked when the admin leaves it and again on Save, with the spec's
 * words; the database checks the same things on save. "Save business details" says "Saved."
 * only after the database confirms the row. The same screen changes the details later.
 *
 * Route: /setup/business-details (setup_steps.screen). The shell wires the route and the Setup
 * list; `onSaved` lets it move on after a save (e.g. back to the Setup list).
 */
export function BusinessDetails({ onSaved }: { onSaved?: () => void }) {
  const { state } = useSession();
  const me = state.status === "signed-in" ? state.me : null;
  const business = me?.businessName ?? null;
  const isAdmin = me?.role === "owner";

  const [loaded, setLoaded] = useState<Loaded>({ status: "loading" });
  const [saved, setSaved] = useState<Details>(EMPTY);
  const [form, setForm] = useState<Details>(EMPTY);
  const [touched, setTouched] = useState<Partial<Record<FieldName, boolean>>>({});
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const load = useCallback(async () => {
    setLoaded({ status: "loading" });
    try {
      const client = currentClient();
      if (!client) throw new Error("not connected");
      // Row rules give only the signed-in person's own business.
      const { data, error: e } = await client.from("clients").select(COLUMNS).maybeSingle();
      if (e) throw e;
      if (!data) {
        setLoaded({
          status: "failed",
          error: makeError("We couldn't find your business. Sign out and sign in again.", "BIZ-NOT-FOUND", SCREEN, business),
        });
        return;
      }
      const details = fromRow(data as ClientRow);
      setSaved(details);
      setForm(details);
      setLoaded({ status: "ready", id: (data as { id: string }).id });
    } catch {
      setLoaded({ status: "failed", error: makeError(CANT_REACH_MESSAGE, "BIZ-LOAD", SCREEN, business) });
    }
  }, [business]);

  useEffect(() => {
    if (isAdmin) void load();
  }, [isAdmin, load]);

  // §10: leaving with unsaved changes asks first (closing or reloading the tab).
  const dirty = loaded.status === "ready" && !sameDetails(form, saved);
  useEffect(() => {
    if (!dirty) return;
    const ask = (e: BeforeUnloadEvent) => e.preventDefault();
    window.addEventListener("beforeunload", ask);
    return () => window.removeEventListener("beforeunload", ask);
  }, [dirty]);

  if (!isAdmin) {
    return (
      <FormPage title={SCREEN} testId="screen-business-details">
        <FormMessage>{ADMIN_ONLY}</FormMessage>
      </FormPage>
    );
  }

  if (loaded.status === "loading") {
    return (
      <FormPage title={SCREEN} testId="screen-business-details">
        <FormMessage>Loading…</FormMessage>
      </FormPage>
    );
  }

  if (loaded.status === "failed") {
    return (
      <FormPage
        title={SCREEN}
        testId="screen-business-details"
        actions={
          <Button variant="neutral" onClick={() => void load()}>
            Try again
          </Button>
        }
      >
        <ErrorBox error={loaded.error} />
      </FormPage>
    );
  }

  const problems = checkAll(form);
  const shown = (f: FieldName) => (touched[f] ? problems[f] : null);
  const change = (f: keyof Details, value: string | boolean) => {
    setNotice(null);
    setForm((d) => ({ ...d, [f]: value }));
  };
  const leave = (f: FieldName) => setTouched((t) => ({ ...t, [f]: true }));

  const save = async () => {
    if (busy) return;
    setNotice(null);
    setError(null);
    setTouched(Object.fromEntries(FIELDS.map((f) => [f, true])));
    const list = FIELDS.map((f) => checkField(f, form)).filter((p): p is string => p !== null);
    if (list.length) {
      setError(makeError(`Fix these, then save again: ${list.join(" ")}`, "BIZ-CHECK", SCREEN, business));
      return;
    }
    setBusy(true);
    try {
      const client = currentClient();
      if (!client) throw new Error("not connected");
      const { data, error: e } = await client
        .from("clients")
        .update(toRow(form))
        .eq("id", loaded.id)
        .select(COLUMNS)
        .maybeSingle();
      if (e) {
        const known = DATABASE_MESSAGES.find((m) => e.message === m);
        setError(
          makeError(
            known ?? "We couldn't save your business details. Try again.",
            known ? "BIZ-REFUSED" : `BIZ-${e.code ?? "FAILED"}`,
            SCREEN,
            business,
          ),
        );
        return;
      }
      if (!data) {
        // Nothing changed: the row rules hid the row (e.g. the business was suspended meanwhile).
        setError(makeError("We couldn't save your business details. Sign out and sign in again.", "BIZ-NO-ROW", SCREEN, business));
        return;
      }
      const details = fromRow(data as ClientRow);
      setSaved(details);
      setForm(details);
      setNotice(SAVED);
      onSaved?.();
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, "BIZ-NETWORK", SCREEN, business));
    } finally {
      setBusy(false);
    }
  };

  return (
    <FormPage
      title={SCREEN}
      testId="screen-business-details"
      onSubmit={() => void save()}
      actions={
        <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
          {busy ? "Saving…" : "Save business details"}
        </Button>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      {notice ? <FormMessage>{notice}</FormMessage> : null}
      <Field
        id="legal-name"
        label="Legal name"
        autoComplete="organization"
        error={shown("legalName")}
        value={form.legalName}
        onChange={(e) => change("legalName", e.target.value)}
        onBlur={() => leave("legalName")}
      />
      <Field
        id="street"
        label="Street address"
        autoComplete="street-address"
        error={shown("street")}
        value={form.street}
        onChange={(e) => change("street", e.target.value)}
        onBlur={() => leave("street")}
      />
      <Field
        id="city"
        label="City"
        autoComplete="address-level2"
        error={shown("city")}
        value={form.city}
        onChange={(e) => change("city", e.target.value)}
        onBlur={() => leave("city")}
      />
      <SelectField
        id="province"
        label="Province or territory"
        placeholder="Choose a province or territory"
        options={PROVINCES.map((p) => ({ value: p.code, label: p.name }))}
        error={shown("province")}
        value={form.province}
        onChange={(e) => change("province", e.target.value)}
        onBlur={() => leave("province")}
      />
      <Field
        id="postal-code"
        label="Postal code"
        autoComplete="postal-code"
        hint="Like A1A 1A1."
        error={shown("postalCode")}
        value={form.postalCode}
        onChange={(e) => change("postalCode", e.target.value)}
        onBlur={() => leave("postalCode")}
      />
      <Field
        id="phone"
        label="Phone"
        type="tel"
        autoComplete="tel"
        error={shown("phone")}
        value={form.phone}
        onChange={(e) => change("phone", e.target.value)}
        onBlur={() => leave("phone")}
      />
      <Field
        id="tax-number"
        label="GST/HST number"
        hint="Like 123456789RT0001."
        disabled={form.notRegistered}
        error={shown("taxNumber")}
        value={form.notRegistered ? "" : form.taxNumber}
        onChange={(e) => change("taxNumber", e.target.value)}
        onBlur={() => leave("taxNumber")}
      />
      <CheckboxField
        id="not-registered"
        label="Not registered for GST/HST"
        checked={form.notRegistered}
        onChange={(e) => change("notRegistered", e.target.checked)}
      />
    </FormPage>
  );
}
