import { useEffect, useState } from "react";
import { useNavigate, useParams } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { missingPersonWords } from "./cancelledInvites";
import { addCert, changeCert, Refused } from "./data";
import {
  canEdit,
  canReadCertsOf,
  CERT_FIELDS,
  certRow,
  checkCert,
  checkCertField,
  hiddenCertsMessage,
  MESSAGES,
  type CertContext,
  type CertField,
  type CertForm,
} from "./peopleRules";
import { paths } from "./paths";
import { NotReady, useMatrix, useMe } from "./useMatrix";

const EMPTY: CertForm = { kindId: "", issuedOn: "", expiresOn: "", note: "" };

/**
 * Certification form (Form layout): Kind (choice), Issued on, Expires on (blank = never expires,
 * said under the field), Note. Each rule checked when leaving a field and again on Save, with the
 * database's words; the database checks the same on save. Add (/person/:personId/add) or change
 * (/person/:personId/certification/:certId). Admin and office only; anyone else is told so.
 */
export function CertificationForm() {
  const { personId = "", certId } = useParams();
  const { me, business } = useMe();
  const { loaded, reload } = useMatrix("Certification", "CERT-LOAD");
  const navigate = useNavigate();
  const [form, setForm] = useState<CertForm>(EMPTY);
  const [start, setStart] = useState<CertForm>(EMPTY);
  const [touched, setTouched] = useState<Partial<Record<CertField, boolean>>>({});
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const changing = Boolean(certId);
  const screen = changing ? "Change certification" : "Add certification";

  const existing = loaded.status === "ready" && certId ? loaded.m.certs.find((c) => c.id === certId && c.userId === personId) : undefined;
  useEffect(() => {
    if (!existing) return;
    const f = { kindId: existing.kindId, issuedOn: existing.issuedOn, expiresOn: existing.expiresOn ?? "", note: existing.note ?? "" };
    setForm(f);
    setStart(f);
  }, [existing]);

  // §10: leaving with unsaved changes asks first (closing or reloading the tab).
  const dirty = JSON.stringify(form) !== JSON.stringify(start);
  useEffect(() => {
    if (!dirty) return;
    const ask = (e: BeforeUnloadEvent) => e.preventDefault();
    window.addEventListener("beforeunload", ask);
    return () => window.removeEventListener("beforeunload", ask);
  }, [dirty]);

  if (!canEdit(me?.role)) {
    return (
      <FormPage title={screen} testId="screen-cert-form">
        <FormMessage>{MESSAGES.onlyAdminOffice}</FormMessage>
      </FormPage>
    );
  }
  const notReady = NotReady({ loaded, retry: () => void reload() });
  if (notReady || loaded.status !== "ready") {
    return (
      <FormPage title={screen} testId="screen-cert-form">
        {notReady}
      </FormPage>
    );
  }
  const person = loaded.m.people.find((p) => p.id === personId);
  if (!person || (changing && !existing)) {
    return (
      <FormPage title={screen} testId="screen-cert-form">
        <FormMessage>
          {!person
            ? missingPersonWords(me?.userId, personId)
            : canReadCertsOf(me, person.id, loaded.m.certsOn)
              ? "This certification isn't there any more."
              : hiddenCertsMessage(person.fullName)}
        </FormMessage>
      </FormPage>
    );
  }

  const ctx: CertContext = {
    personName: person.fullName,
    heldKindIds: loaded.m.certs.filter((c) => c.userId === person.id && c.id !== certId).map((c) => c.kindId),
    kinds: loaded.m.kinds,
    currentKindId: existing?.kindId ?? null,
  };
  // Archived kinds can't be given out: only kinds in use, plus the one this row already has.
  const options = loaded.m.kinds
    .filter((k) => !k.archived || k.id === existing?.kindId)
    .map((k) => ({ value: k.id, label: k.name }));
  const shown = (f: CertField) => (touched[f] ? checkCertField(f, form, ctx) : null);
  const change = (f: keyof CertForm, value: string) => setForm((d) => ({ ...d, [f]: value }));
  const leave = (f: CertField) => setTouched((t) => ({ ...t, [f]: true }));
  const back = () => void navigate(paths.person(person.id));

  const save = async () => {
    if (busy) return;
    setError(null);
    setTouched(Object.fromEntries(CERT_FIELDS.map((f) => [f, true])));
    const problems = checkCert(form, ctx);
    if (problems.length) {
      setError(makeError(`Fix these, then save again: ${problems.join(" ")}`, "CERT-CHECK", screen, business));
      return;
    }
    setBusy(true);
    try {
      if (existing) await changeCert(existing.id, certRow(form));
      else await addCert(person.id, certRow(form));
      setStart(form); // saved: nothing unsaved is left, so leaving doesn't ask
      void navigate(paths.person(person.id));
    } catch (e) {
      setError(
        e instanceof Refused
          ? makeError(e.message, "CERT-REFUSED", screen, business)
          : makeError(CANT_REACH_MESSAGE, "CERT-SAVE", screen, business),
      );
    } finally {
      setBusy(false);
    }
  };

  return (
    <FormPage
      title={`${screen}: ${person.fullName}`}
      testId="screen-cert-form"
      onSubmit={() => void save()}
      actions={
        <>
          <Button variant="neutral" onClick={back}>
            Cancel
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
            {busy ? "Saving…" : "Save certification"}
          </Button>
        </>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      {options.length === 0 ? (
        <FormMessage>No certification types yet. Add them under Certification types first.</FormMessage>
      ) : null}
      <SelectField
        id="cert-kind"
        label="Certification"
        placeholder="Choose a certification"
        options={options}
        error={shown("kindId")}
        value={form.kindId}
        onChange={(e) => change("kindId", e.target.value)}
        onBlur={() => leave("kindId")}
      />
      <Field
        id="cert-issued"
        label="Issued on"
        type="date"
        error={shown("issuedOn")}
        value={form.issuedOn}
        onChange={(e) => change("issuedOn", e.target.value)}
        onBlur={() => leave("issuedOn")}
      />
      <Field
        id="cert-expires"
        label="Expires on"
        type="date"
        hint="Leave blank if it never expires."
        error={shown("expiresOn")}
        value={form.expiresOn}
        onChange={(e) => change("expiresOn", e.target.value)}
        onBlur={() => leave("expiresOn")}
      />
      <Field id="cert-note" label="Note" value={form.note} onChange={(e) => change("note", e.target.value)} />
    </FormPage>
  );
}
