import { useCallback, useState } from "react";
import { useNavigate, useParams } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import type { AppError } from "@/lib/errors";
import { db, must, networkError, saveError, useAskBeforeLeaving, useBusiness, useCanBill, useIsOffice, useLoad } from "./data";
import { loadJobBilling, type JobBillingView } from "./JobBilling";
import { Note, NotReady } from "./parts";
import { paths } from "./paths";
import { notFoundWords, stepAmount } from "./rules";

type Kind = "deposit" | "progress";
type Data = { billing: JobBillingView; jobNumber: number };
type Values = { by: "amount" | "percent"; value: string; note: string };

/**
 * Make deposit invoice / Make progress invoice (Form, slice 5.6), from the Job page's Billing piece:
 * by amount ($) or by percent of the agreed total (time and materials: of the estimate), and a note.
 * The database works the amount out (percent before tax, rounded half up), refuses every rule with
 * its own words (set price: never past the agreed total), and makes a draft; the draft opens.
 */
export function StepForm({ kind }: { kind: Kind }) {
  const { jobId = "" } = useParams();
  const canBill = useCanBill();
  const isOffice = useIsOffice();
  const title = kind === "deposit" ? "Make deposit invoice" : "Make progress invoice";
  const load = useCallback(async (): Promise<Data | null> => {
    const [billing, job] = await Promise.all([
      loadJobBilling(jobId),
      db().from("jobs_job_v1").select("number").eq("id", jobId).maybeSingle(),
    ]);
    const j = must(job) as { number: number } | null;
    return billing && j ? { billing, jobNumber: j.number } : null;
  }, [jobId]);
  const { state, reload } = useLoad(load, "JOB-BILLING-STEP", title, notFoundWords(canBill, "This job wasn't made from a quote.", isOffice));
  const testId = kind === "deposit" ? "screen-deposit-form" : "screen-progress-form";
  if (state.status !== "ready") return <NotReady title={title} testId={testId} state={state} reload={() => void reload()} />;
  return <StepFormView kind={kind} title={title} testId={testId} data={state.data} />;
}

function StepFormView({ kind, title, testId, data }: { kind: Kind; title: string; testId: string; data: Data }) {
  const { billing, jobNumber } = data;
  const navigate = useNavigate();
  const business = useBusiness();
  const start: Values = { by: "percent", value: "", note: "" };
  const [v, setV] = useState<Values>(start);
  const [error, setError] = useState<string | undefined>(undefined);
  const [saveErr, setSaveErr] = useState<AppError | null>(null);
  const [busy, setBusy] = useState(false);
  useAskBeforeLeaving(JSON.stringify(v) !== JSON.stringify(start) && !busy);
  const back = () => void navigate(paths.job(billing.job_id));
  const of = billing.set_price ? "the agreed total" : "the estimate";

  const save = async () => {
    if (busy) return;
    const found = stepAmount(v.by, v.value);
    if (found.error !== undefined) {
      setError(found.error);
      setSaveErr(null);
      return;
    }
    setError(undefined);
    setBusy(true);
    setSaveErr(null);
    try {
      const { data: id, error: e } = await db().rpc(kind === "deposit" ? "money_draft_deposit" : "money_draft_progress", {
        job_id: billing.job_id,
        amount_cents: found.amount_cents,
        percent: found.percent,
        note: v.note.trim() || null,
      });
      if (e || !id) {
        setSaveErr(saveError(e, "invoice", "JOB-BILLING-STEP", title, business));
        return;
      }
      void navigate(paths.invoice(id as string));
    } catch {
      setSaveErr(networkError("JOB-BILLING-STEP", title, business));
    } finally {
      setBusy(false);
    }
  };

  return (
    <FormPage
      title={title}
      testId={testId}
      onSubmit={() => void save()}
      actions={
        <>
          <Button variant="neutral" onClick={back}>
            Cancel
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
            {busy ? "Making invoice…" : "Make draft"}
          </Button>
        </>
      }
    >
      <Note testId="step-billing-words">
        Job {jobNumber}, {billing.quote_label}: {billing.words}
      </Note>
      {saveErr ? <ErrorBox error={saveErr} /> : null}
      <SelectField
        id="step-by"
        label="Bill by"
        placeholder="Choose amount or percent"
        options={[
          { value: "percent", label: `Percent of ${of}` },
          { value: "amount", label: "Amount" },
        ]}
        value={v.by}
        onChange={(e) => {
          setError(undefined);
          setV((x) => ({ ...x, by: e.target.value === "amount" ? "amount" : "percent" }));
        }}
      />
      <Field
        id="step-value"
        label={v.by === "percent" ? "Percent (%)" : "Amount before tax ($)"}
        required
        inputMode="decimal"
        value={v.value}
        onChange={(e) => {
          setError(undefined);
          setV((x) => ({ ...x, value: e.target.value }));
        }}
        onBlur={() => setError(v.value.trim() ? stepAmount(v.by, v.value).error : undefined)}
        error={error}
      />
      <Field id="step-note" label="Note (optional)" value={v.note} onChange={(e) => setV((x) => ({ ...x, note: e.target.value }))} />
    </FormPage>
  );
}
