import { useCallback, useState } from "react";
import { useNavigate, useParams } from "react-router";
import { useFrame } from "@/components/app/AppFrame";
import { CheckboxField, SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { ListCard, ListCards, ListCell, ListTable } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import {
  dateWords,
  db,
  JOB_COLUMNS,
  loadPermits,
  loadSeesCost,
  loadWorkOrders,
  loadWorkOrdersOn,
  must,
  PERMIT_STATUSES,
  saveError,
  useAskBeforeLeaving,
  useBusiness,
  useCanChange,
  useLoad,
  type JobRow,
  type PermitRow,
  type PermitStatus,
  type WorkOrderRow,
} from "./data";
import { Note, NotReady } from "./parts";
import { paths } from "./paths";
import { DOCUMENT_WORDS, MESSAGES, permitKindProblem, PLAN_WORDS } from "./rules";

/**
 * Slice 5.4: permits on a job (jobs SPEC "Slice 5.4"; oversight/SPEC_DRAFT_5_4_planning.md).
 *
 *   PermitsTab   the Job page's "Permits" tab (work orders on): kind, number, status, valid dates
 *                and which work orders need it; "Add permit" ('jobs').
 *   PermitForm   /m/jobs/job/:jobId/permits/new and .../permits/:permitId (jobs_save_permit, one
 *                call: the permit and its work orders, all or nothing).
 * A permit that isn't approved, or isn't valid on a work order's day, is a warning on that work
 * order (jobs_work_order_warnings_v1); it never stops the work. A tech sees only the permits of
 * work orders they're on. The cost (job_permit_costs) shows only to people with see_cost: without
 * it, no Cost column and no Cost field (audit D6, 2026-12-24).
 */

const dash = (v: string | null | undefined) => (v && v.trim() ? v : "—");

/** "$350.00", or "—". */
export function centsWords(cents: number | null | undefined): string {
  if (cents === null || cents === undefined) return "—";
  return `$${(cents / 100).toLocaleString("en-CA", { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;
}

/** "Dec 21, 2026 to Jan 10, 2027", "From Dec 21, 2026", "Until Jan 10, 2027", or "—". */
function validWords(p: PermitRow): string {
  if (p.valid_from && p.valid_to) return `${dateWords(p.valid_from)} to ${dateWords(p.valid_to)}`;
  if (p.valid_from) return `From ${dateWords(p.valid_from)}`;
  if (p.valid_to) return `Until ${dateWords(p.valid_to)}`;
  return "—";
}

function statusBadge(s: PermitStatus) {
  const label = PERMIT_STATUSES.find((x) => x.id === s)?.label ?? s;
  return <StatusBadge tone={s === "approved" ? "done" : "todo"} label={label} />;
}

function forWords(p: PermitRow, workOrders: WorkOrderRow[]): string {
  const words = workOrders.filter((w) => p.work_order_ids.includes(w.id)).map((w) => `WO ${w.number}`);
  return words.length ? words.join(", ") : "—";
}

export function PermitsTab({ job, workOrders, permits }: { job: JobRow; workOrders: WorkOrderRow[]; permits: PermitRow[] }) {
  const canChange = useCanChange();
  const navigate = useNavigate();
  const { layout } = useFrame();
  const editable = job.status === "open" || job.status === "scheduled";
  const open = (p: PermitRow) => void navigate(paths.permit(job.id, p.id));
  const linkable = canChange && editable;
  const seesCost = permits.some((p) => p.cost_cents !== undefined);

  const name = (p: PermitRow) =>
    linkable ? (
      <a
        href={paths.permit(job.id, p.id)}
        className="text-link underline wrap-anywhere"
        onClick={(e) => {
          e.preventDefault();
          open(p);
        }}
      >
        {p.kind}
      </a>
    ) : (
      <span className="wrap-anywhere">{p.kind}</span>
    );

  return (
    <div className="flex flex-col gap-4" data-testid="job-permits">
      {linkable ? (
        <div className="flex justify-end">
          <Button variant="main" onClick={() => void navigate(paths.addPermit(job.id))}>
            Add permit
          </Button>
        </div>
      ) : null}
      {permits.length === 0 ? (
        <p className="m-0 text-body text-muted">No permits on this job.</p>
      ) : layout === "touch" ? (
        <ListCards>
          {permits.map((p) => (
            <ListCard
              key={p.id}
              testId="permit-row"
              title={name(p)}
              badge={statusBadge(p.status)}
              facts={
                <>
                  {dash(p.number)}. {dash(p.issued_by)}. Valid: {validWords(p)}. For: {forWords(p, workOrders)}.
                </>
              }
            />
          ))}
        </ListCards>
      ) : (
        <ListTable head={seesCost ? ["Permit", "Number", "Issued by", "Cost", "Valid", "For", "Status"] : ["Permit", "Number", "Issued by", "Valid", "For", "Status"]}>
          {permits.map((p) => (
            <tr key={p.id} data-testid="permit-row">
              {/* Second exploratory pass #5: a long name wraps, even one long word. */}
              <ListCell className="wrap-anywhere">{name(p)}</ListCell>
              <ListCell>{dash(p.number)}</ListCell>
              <ListCell>{dash(p.issued_by)}</ListCell>
              {seesCost ? <ListCell>{centsWords(p.cost_cents)}</ListCell> : null}
              <ListCell>{validWords(p)}</ListCell>
              <ListCell>{forWords(p, workOrders)}</ListCell>
              <ListCell>{statusBadge(p.status)}</ListCell>
            </tr>
          ))}
        </ListTable>
      )}
    </div>
  );
}

// ---------------------------------------------------------------- Add and Edit permit

type FormData = { job: JobRow; workOrders: WorkOrderRow[]; permit: PermitRow | null; seesCost: boolean };

/** "350" or "350.5" or "350.50" -> 35050 cents; "" -> null; anything else -> undefined (a problem). */
export function readDollars(v: string): number | null | undefined {
  const t = v.trim().replace(/^\$/, "").replace(/,/g, "");
  if (!t) return null;
  if (!/^\d+(\.\d{1,2})?$/.test(t)) return undefined;
  return Math.round(Number(t) * 100);
}

export function PermitForm() {
  const { jobId = "", permitId } = useParams();
  const title = permitId ? "Edit permit" : "Add permit";
  const canChange = useCanChange();
  const load = useCallback(async (): Promise<FormData | null> => {
    const [j, workOrders, on, permits, seesCost] = await Promise.all([
      db().from("jobs").select(JOB_COLUMNS).eq("id", jobId).maybeSingle(),
      loadWorkOrders(jobId),
      loadWorkOrdersOn(),
      loadPermits(jobId),
      loadSeesCost(),
    ]);
    const job = must(j) as JobRow | null;
    if (!job || !on) return null;
    const permit = permitId ? (permits.find((p) => p.id === permitId) ?? null) : null;
    if (permitId && !permit) return null;
    return { job, workOrders, permit, seesCost };
  }, [jobId, permitId]);
  const { state, reload } = useLoad(load, "PERMIT-FORM", title, "We couldn't find that permit.");
  if (!canChange) {
    return (
      <FormPage title={title} testId="screen-permit-form">
        <FormMessage>{MESSAGES.changers} Ask your admin.</FormMessage>
      </FormPage>
    );
  }
  if (state.status !== "ready") return <NotReady title={title} testId="screen-permit-form" state={state} reload={() => void reload()} />;
  return <PermitFormView key={permitId ?? "new"} title={title} data={state.data} />;
}

function PermitFormView({ title, data }: { title: string; data: FormData }) {
  const { job, workOrders, permit: p, seesCost } = data;
  const navigate = useNavigate();
  const business = useBusiness();
  const start = {
    kind: p?.kind ?? "",
    issuedBy: p?.issued_by ?? "",
    number: p?.number ?? "",
    cost: p?.cost_cents != null ? (p.cost_cents / 100).toFixed(2) : "",
    status: (p?.status ?? "needed") as PermitStatus,
    from: p?.valid_from ?? "",
    to: p?.valid_to ?? "",
    notes: p?.notes ?? "",
    wos: [...(p?.work_order_ids ?? [])].sort(),
  };
  const [kind, setKind] = useState(start.kind);
  const [issuedBy, setIssuedBy] = useState(start.issuedBy);
  const [number, setNumber] = useState(start.number);
  const [cost, setCost] = useState(start.cost);
  const [status, setStatus] = useState<PermitStatus>(start.status);
  const [from, setFrom] = useState(start.from);
  const [to, setTo] = useState(start.to);
  const [notes, setNotes] = useState(start.notes);
  const [wos, setWos] = useState<string[]>(start.wos);
  const [touched, setTouched] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const dirty =
    kind !== start.kind || issuedBy !== start.issuedBy || number !== start.number || cost !== start.cost || status !== start.status ||
    from !== start.from || to !== start.to || notes !== start.notes || [...wos].sort().join() !== start.wos.join();
  useAskBeforeLeaving(dirty && !busy);

  // Second exploratory pass #5: at most 60 characters (the database says the same).
  const kindProblem = permitKindProblem(kind);
  const cents = seesCost ? readDollars(cost) : null;
  const costProblem = cents === undefined ? DOCUMENT_WORDS.dollars : null;
  const datesProblem = from && to && to < from ? PLAN_WORDS.permitDates : null;
  const back = () => void navigate(paths.job(job.id));
  // Second exploratory pass #15: after a save (a fixed one too) the job page opens on Permits.
  const saved = () => void navigate(paths.jobTab(job.id, "permits"));

  const save = async () => {
    if (busy) return;
    setTouched(true);
    setError(null);
    const problems = ([kindProblem, costProblem, datesProblem] as (string | null)[]).filter((x): x is string => !!x);
    if (problems.length) {
      setError(makeError(`Fix these, then save again: ${problems.join(" ")}`, "PERMIT-CHECK", title, business));
      return;
    }
    setBusy(true);
    try {
      const { error: e } = await db().rpc("jobs_save_permit", {
        permit_id: p?.id ?? null,
        job_id: job.id,
        kind: kind.trim(),
        issued_by: issuedBy.trim() || null,
        number: number.trim() || null,
        // Without see_cost nothing is sent: the cost stays as it was (jobs_save_permit).
        cost_cents: seesCost ? (cents ?? null) : null,
        status,
        valid_from: from || null,
        valid_to: to || null,
        notes: notes.trim() || null,
        work_order_ids: wos,
      });
      if (e) {
        setError(saveError(e, "permit", "PERMIT-SAVE", title, business));
        return;
      }
      saved();
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, "PERMIT-SAVE-NETWORK", title, business));
    } finally {
      setBusy(false);
    }
  };

  return (
    <FormPage
      title={p ? `Edit permit on job ${job.number}` : `Add a permit to job ${job.number}`}
      testId="screen-permit-form"
      onSubmit={() => void save()}
      actions={
        <>
          <Button variant="neutral" onClick={back} disabled={busy}>
            Cancel
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
            {busy ? "Saving…" : "Save permit"}
          </Button>
        </>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      <Field
        id="permit-kind"
        label="Permit"
        hint="What kind, e.g. Building permit."
        value={kind}
        error={touched ? kindProblem : null}
        onChange={(e) => setKind(e.target.value)}
        onBlur={() => setTouched(true)}
      />
      <span className="flex flex-wrap gap-3">
        <Field id="permit-issued-by" label="Issued by (optional)" value={issuedBy} onChange={(e) => setIssuedBy(e.target.value)} />
        <Field id="permit-number" label="Number (optional)" value={number} onChange={(e) => setNumber(e.target.value)} />
      </span>
      {seesCost ? (
        <Field
          id="permit-cost"
          label="Cost (optional)"
          inputMode="decimal"
          value={cost}
          error={touched ? costProblem : null}
          onChange={(e) => setCost(e.target.value)}
          onBlur={() => setTouched(true)}
        />
      ) : null}
      <SelectField
        id="permit-status"
        label="Status"
        placeholder="Choose a status"
        options={PERMIT_STATUSES.map((s) => ({ value: s.id, label: s.label }))}
        value={status}
        onChange={(e) => setStatus((e.target.value || "needed") as PermitStatus)}
      />
      <span className="flex flex-wrap gap-3">
        <Field id="permit-from" label="Valid from (optional)" type="date" value={from} onChange={(e) => setFrom(e.target.value)} />
        <Field
          id="permit-to"
          label="Valid until (optional)"
          type="date"
          value={to}
          error={touched ? datesProblem : null}
          onChange={(e) => setTo(e.target.value)}
          onBlur={() => setTouched(true)}
        />
      </span>
      <fieldset className="m-0 flex flex-col gap-3 border-0 p-0" data-testid="permit-work-orders">
        <legend className="mb-2 text-body font-medium text-text">Work orders that need it</legend>
        {workOrders.map((w) => (
          <CheckboxField
            key={w.id}
            id={`permit-wo-${w.number}`}
            label={`WO ${w.number} ${w.title}`}
            checked={wos.includes(w.id)}
            onChange={(e) => setWos((list) => (e.target.checked ? [...list, w.id] : list.filter((x) => x !== w.id)))}
          />
        ))}
        <Note>A permit that isn't approved, or isn't valid on a work order's day, shows as a warning on that work order; it never stops the work.</Note>
      </fieldset>
      <Field id="permit-notes" label="Notes (optional)" value={notes} onChange={(e) => setNotes(e.target.value)} />
    </FormPage>
  );
}
