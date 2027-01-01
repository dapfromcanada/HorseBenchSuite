import { useCallback, useEffect, useRef, useState } from "react";
import { useLocation, useNavigate, useParams } from "react-router";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { DetailPage } from "@/components/app/DetailPage";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field } from "@/components/app/FormPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { JobPartsTab, ToBuyTab } from "@modules/inventory/ui";
import { JobBilling, JobChangeOrders, JobInvoice, QuotedVsActual } from "@modules/money/ui";
import { RecallDialog } from "@modules/scheduling/ui";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import {
  dateWords,
  db,
  JOB_COLUMNS,
  loadAssignments,
  loadCertNames,
  loadCheckouts,
  loadModuleOn,
  loadFieldWork,
  loadJobAgreed,
  loadJobHasBilling,
  loadNames,
  loadQuotesRequired,
  loadTimeZone,
  loadToBuyWarnings,
  loadPermits,
  loadWorkOrders,
  loadWorkOrdersOn,
  must,
  requiredWords,
  saveError,
  useBusiness,
  useCanBill,
  useCanChange,
  useCanQuote,
  useCanSchedule,
  useIsOffice,
  useLoad,
  useMyId,
  type AssignmentView,
  type CheckinRow,
  type CheckoutView,
  type FieldItem,
  type JobAgreed,
  type JobRow,
  type Names,
  type PermitRow,
  type WorkOrderRow,
} from "./data";
import { FieldWorkTab } from "./FieldWork";
import { Note, NotReady, WarningBox } from "./parts";
import { paths } from "./paths";
import { jobDueWarnings, minutesToWords, outWords, showInvoiceFact, statusBadge, tabFrom, todayIn } from "./rules";
import { PermitsTab } from "./Permits";
import { WorkOrdersTab } from "./WorkOrders";

/** assignment and checkout: undefined = the view couldn't be read; null = none. */
type Data = {
  job: JobRow;
  names: Names;
  assignment: AssignmentView | null | undefined;
  checkout: CheckoutView | null | undefined;
  checkins: CheckinRow[];
  items: FieldItem[];
  timeZone: string;
  /** Phase 3: inventory's Parts tab and money's Invoice piece show only when their module is on. */
  partsOn: boolean;
  moneyOn: boolean;
  /** Slice 5.2: the job's work orders, or null while the business's "Work orders" setting is off. */
  workOrders: WorkOrderRow[] | null;
  /** Slice 5.4: the job's permits (work orders on; a tech sees only those of work orders they're on). */
  permits: PermitRow[];
  /** Slice 5.5: the quote number and agreed total (money's; only with 'quotes' and Quotes required on), or null. */
  agreed: JobAgreed | null;
  /** Slice 5.5: money's Quotes required setting (no settings row = on; can't read = off). */
  quotesRequired: boolean;
  /** Slice 5.6: money_job_billing_v1 has a row (a job from a quote, the person has 'billing'). */
  hasBilling: boolean;
  /** Slice 5.7, work orders off and inventory on: work order 1 (for the To buy tab) and its to_buy warning. */
  firstWorkOrder: WorkOrderRow | null;
  toBuy: string[];
  /** Audit D5: the named certification problems this person may read (job_cert_warnings), done jobs only. */
  certNames: string[];
};

const dash = (v: string | null | undefined) => (v && v.trim() ? v : "—");

/**
 * Job (SPEC "Screens": Detail page). Title "Job 1361" with its status badge; side panel: customer,
 * site, machine, job type and its certifications, due, and (scheduled) who is assigned when, from
 * scheduling_assignment_v1, with a "Problem" badge if scheduling's live check finds one.
 * Buttons for an Admin or office person, by status:
 *   open:      Edit job, Schedule (scheduling's form), Cancel job (asks; jobs_cancel)
 *   scheduled: Edit job, Mark done, Move (scheduling's form), Take off schedule (asks;
 *              scheduling_unassign), Cancel job (asks; scheduling_cancel_job, which takes it off
 *              the schedule first)
 *   checked_out (Phase 2): "Out on Tom Kowalczyk's tablet since Dec 9, 2026" (jobs_checkout_v1,
 *              the shop's date); the only button is Recall (asks with scheduling's words and a
 *              reason: scheduling's RecallDialog, which calls scheduling_recall). Everything else is frozen while out.
 * A tech sees the page read-only, plus Mark done on a job assigned to them.
 * Slice 5.5: a job made from a quote shows "Quote Q-2031" and the agreed total ("Quoted $17,950 +
 * CO-1 $3,200 = $21,150", money's words) to people with 'quotes' while Quotes required is on.
 * A red "Needs review" badge sits beside the status while a check-in from the tablet needs review;
 * the Field work tab (FieldWork.tsx) shows the reasons and the office's Reviewed.
 */
export function JobPage() {
  const { jobId = "" } = useParams();
  const load = useCallback(async (): Promise<Data | null> => {
    const [j, names, assignments, checkouts, field, timeZone, partsOn, moneyOn, workOrdersOn, quotesRequired, agreed, hasBilling] = await Promise.all([
      db().from("jobs").select(JOB_COLUMNS).eq("id", jobId).maybeSingle(),
      loadNames(),
      loadAssignments([jobId]),
      loadCheckouts([jobId]),
      loadFieldWork(jobId),
      loadTimeZone(),
      loadModuleOn("inventory"),
      loadModuleOn("money"),
      loadWorkOrdersOn(),
      loadQuotesRequired(),
      loadJobAgreed(jobId),
      loadJobHasBilling(jobId),
    ]);
    const job = must(j) as JobRow | null;
    if (!job) return null;
    // Slice 5.7: with work orders off, the To buy list (and its warning) is work order 1's, on this page.
    const oneOnly = partsOn && !workOrdersOn;
    const [firstWorkOrder, toBuy] = oneOnly
      ? await Promise.all([
          loadWorkOrders(job.id).then((ws) => ws.find((w) => w.number === 1) ?? null).catch(() => null),
          loadToBuyWarnings(job.id),
        ])
      : [null, [] as string[]];
    return {
      job,
      names,
      assignment: assignments ? (assignments.get(job.id) ?? null) : undefined,
      checkout: checkouts ? (checkouts.get(job.id) ?? null) : undefined,
      checkins: field.checkins,
      items: field.items,
      timeZone,
      partsOn,
      moneyOn,
      workOrders: workOrdersOn ? await loadWorkOrders(job.id) : null,
      permits: workOrdersOn ? await loadPermits(job.id).catch(() => [] as PermitRow[]) : [],
      agreed: quotesRequired ? agreed : null,
      quotesRequired,
      hasBilling,
      firstWorkOrder,
      toBuy,
      certNames: job.status === "done" ? await loadCertNames(job.id) : [],
    };
  }, [jobId]);
  const { state, reload, refresh } = useLoad(load, "JOB-PAGE", "Job", "We couldn't find that job.");
  if (state.status !== "ready") return <NotReady title="Job" testId="screen-job" state={state} reload={() => void reload()} />;
  return <JobView data={state.data} reload={() => void reload()} refresh={() => void refresh()} />;
}

function JobView({ data, reload, refresh }: { data: Data; reload: () => void; refresh: () => void }) {
  const { job, names, assignment, checkout } = data;
  const canChange = useCanChange();
  const canSchedule = useCanSchedule();
  const isOffice = useIsOffice();
  const canQuote = useCanQuote();
  const canBill = useCanBill();
  const myId = useMyId();
  const business = useBusiness();
  const navigate = useNavigate();
  const [asking, setAsking] = useState<null | "cancel" | "unassign" | "recall">(null);
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);

  // Second exploratory pass #15: "?tab=permits" (after Save permit) opens that tab, once per
  // arrival. The shared Detail page opens its first tab, so the tab is chosen as a click would.
  const location = useLocation();
  const opened = useRef<string | null>(null);
  const askedTab = tabFrom(location.search, data.workOrders ? ["work-orders", "permits"] : []);
  useEffect(() => {
    if (!askedTab || opened.current === location.key) return;
    opened.current = location.key;
    document.getElementById(`tab-${askedTab}`)?.click();
  }, [askedTab, location.key]);

  const title = `Job ${job.number}`;
  const b = statusBadge(job.status);
  const name = <T extends { id: string; name: string }>(list: T[], id: string | null) => list.find((x) => x.id === id)?.name ?? "";
  const editable = job.status === "open" || job.status === "scheduled";

  const scheduled = job.status === "scheduled";
  const out = job.status === "checked_out";
  const needsReview = data.checkins.some((c) => c.outcome === "needs_review" && !c.reviewed_at);
  const outPerson = checkout?.person_name ?? assignment?.person_name ?? "";
  const mine = !!assignment && assignment.user_id === myId;
  const hasProblem = !!assignment?.problems && assignment.problems.length > 0;

  // Cancel: an open job through jobs_cancel; a scheduled one through scheduling_cancel_job, which
  // takes it off the schedule first. Take off schedule: scheduling_unassign.
  const run = async (what: "cancel" | "unassign") => {
    if (busy) return;
    setBusy(true);
    setError(null);
    const code = what === "cancel" ? "JOB-CANCEL" : "JOB-UNASSIGN";
    try {
      const r = reason.trim() || null;
      const { error: e } =
        what === "unassign"
          ? await db().rpc("scheduling_unassign", { job_id: job.id })
          : scheduled
            ? await db().rpc("scheduling_cancel_job", { job_id: job.id, reason: r })
            : await db().rpc("jobs_cancel", { job_id: job.id, reason: r });
      if (e) {
        setError(saveError(e, "job", code, title, business));
        return;
      }
      setAsking(null);
      reload();
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, `${code}-NETWORK`, title, business));
    } finally {
      setBusy(false);
    }
  };
  const ask = (what: "cancel" | "unassign" | "recall") => {
    setReason("");
    setError(null);
    setAsking(what);
  };

  const details = (
    <div className="flex flex-col gap-4">
      <p data-testid="job-description" className="m-0 whitespace-pre-wrap wrap-anywhere text-body text-text">
        {job.description}
      </p>
      <Note>Created {dateWords(job.created_at.slice(0, 10))}.</Note>
      {job.status === "done" ? (
        <Note testId="job-done">
          Done on {dateWords(job.done_on)}. Time worked: {minutesToWords(job.labour_minutes)}.
          {job.done_note ? ` ${job.done_note}` : ""}
        </Note>
      ) : null}
      {job.status === "done" ? <WarningBox warnings={[...(job.done_warnings ?? []), ...data.certNames]} testId="job-done-warnings" /> : null}
      {data.toBuy.length ? <WarningBox warnings={data.toBuy} testId="job-to-buy-warnings" /> : null}
      {/* Second exploratory pass #10: a due date before the shop's today warns while the job isn't done. */}
      <WarningBox warnings={jobDueWarnings(job.due_on, todayIn(data.timeZone), job.status)} testId="job-due-warnings" />
      {job.status === "cancelled" ? (
        <Note testId="job-cancelled">Cancelled.{job.cancel_reason ? ` Reason: ${job.cancel_reason}` : ""}</Note>
      ) : null}
    </div>
  );

  return (
    <>
      <DetailPage
        title={title}
        badge={
          <>
            <StatusBadge tone={b.tone} label={b.label} />
            {needsReview ? <StatusBadge tone="danger" label="Needs review" testId="job-needs-review" /> : null}
          </>
        }
        testId="screen-job"
        actions={
          (canChange || canSchedule) && editable ? (
            <>
              {canChange ? (
                <Button variant="neutral" onClick={() => ask("cancel")}>
                  Cancel job
                </Button>
              ) : null}
              {canSchedule && scheduled ? (
                <Button variant="neutral" onClick={() => ask("unassign")}>
                  Take off schedule
                </Button>
              ) : null}
              {canChange ? (
                <Button variant="neutral" onClick={() => void navigate(paths.editJob(job.id))}>
                  Edit job
                </Button>
              ) : null}
              {scheduled ? (
                <>
                  {canSchedule ? (
                    <Button variant="neutral" onClick={() => void navigate(paths.schedule(job.id))}>
                      Move
                    </Button>
                  ) : null}
                  {canChange || mine ? (
                    <Button variant="main" onClick={() => void navigate(paths.markDone(job.id))}>
                      Mark done
                    </Button>
                  ) : null}
                </>
              ) : canSchedule ? (
                <Button variant="main" onClick={() => void navigate(paths.schedule(job.id))}>
                  Schedule
                </Button>
              ) : null}
            </>
          ) : canSchedule && out ? (
            <Button variant="main" onClick={() => ask("recall")}>
              Recall
            </Button>
          ) : scheduled && mine ? (
            <Button variant="main" onClick={() => void navigate(paths.markDone(job.id))}>
              Mark done
            </Button>
          ) : null
        }
        facts={[
          { label: "Customer", value: dash(name(names.customers, job.customer_id)) },
          { label: "Site", value: dash(name(names.sites, job.site_id)) },
          { label: "Machine", value: dash(name(names.machines, job.equipment_id)) },
          { label: "Job type", value: dash(name(names.types, job.job_type_id)) },
          { label: "Certifications needed", value: requiredWords(names, job.job_type_id) },
          { label: "Due", value: dash(dateWords(job.due_on)) },
          // Slice 5.5: a job made from a quote. money_job_agreed_v1 gives no rows without 'quotes'.
          ...(data.agreed
            ? [
                { label: "Quote", value: <span data-testid="job-quote">{data.agreed.quote_number}</span> },
                { label: "Agreed total", value: <span data-testid="job-agreed-total">{data.agreed.words}</span> },
              ]
            : []),
          ...(out && checkout
            ? [
                {
                  label: "Out",
                  value: <span data-testid="job-out">{outWords(checkout.person_name, dateWords(todayIn(data.timeZone, new Date(checkout.checked_out_at))))}</span>,
                },
              ]
            : []),
          ...(scheduled || out
            ? [
                {
                  label: "Assigned",
                  value: assignment ? (
                    <span className="inline-flex flex-wrap items-center gap-2" data-testid="job-assigned">
                      {assignment.person_name}, {dateWords(assignment.work_on)}
                      {hasProblem ? <StatusBadge tone="danger" label="Problem" /> : null}
                    </span>
                  ) : assignment === undefined ? (
                    "We couldn't load the schedule."
                  ) : (
                    "—"
                  ),
                },
              ]
            : []),
          // money's piece (agreed by mail 2026-12-09): office only, when money is on. Explore #2
          // (2026-12-27): and only with "Make invoices" ('billing'); without it the fact was empty.
          ...(showInvoiceFact({ isOffice, moneyOn: data.moneyOn, canBill })
            ? [{ label: "Invoice", value: <JobInvoice jobId={job.id} jobNumber={job.number} jobStatus={job.status} onChanged={refresh} /> }]
            : []),
        ]}
        tabs={[
          { id: "details", label: "Details", content: details },
          // Slice 5.2: only while "Work orders" is on; off, the page is as before.
          ...(data.workOrders
            ? [
                { id: "work-orders", label: "Work orders", content: <WorkOrdersTab job={job} workOrders={data.workOrders} assignment={assignment} /> },
                // Slice 5.4: permits, with the work orders that need each one.
                { id: "permits", label: "Permits", content: <PermitsTab job={job} workOrders={data.workOrders} permits={data.permits} /> },
              ]
            : []),
          {
            id: "field-work",
            label: "Field work",
            content: (
              <FieldWorkTab checkins={data.checkins} items={data.items} timeZone={data.timeZone} canChange={isOffice} title={title} reload={refresh} />
            ),
          },
          // inventory's tab (agreed by mail 2026-12-09), when the inventory add-on is on. The
          // shop's word is "Parts" (Derek, 2026-12-09).
          ...(data.partsOn
            ? [{
                id: "parts",
                label: "Parts",
                content: (
                  <JobPartsTab jobId={job.id} jobNumber={job.number} status={job.status} canChange={isOffice} outOn={out ? outPerson || null : null} onChanged={refresh} />
                ),
              }]
            : []),
          // Slice 5.7: inventory's To buy list, here for work order 1 while work orders are off (on,
          // it's on the Work order page).
          ...(data.partsOn && data.firstWorkOrder
            ? [{
                id: "to-buy",
                label: "To buy",
                content: (
                  <ToBuyTab
                    workOrderId={data.firstWorkOrder.id}
                    workOrderNumber={data.firstWorkOrder.number}
                    jobNumber={job.number}
                    status={data.firstWorkOrder.status}
                    onChanged={refresh}
                  />
                ),
              }]
            : []),
          // Slice 5.5: money's change orders (asked by mail 2026-12-21), for people with 'quotes'
          // while money is on and Quotes required is on.
          ...(data.moneyOn && data.quotesRequired && canQuote
            ? [{
                id: "change-orders",
                label: "Change orders",
                content: <JobChangeOrders jobId={job.id} jobNumber={job.number} jobStatus={job.status} />,
              }]
            : []),
          // Slice 5.6: money's billing in steps (mail 2026-12-22), on a job made from a quote, for
          // people with 'billing' (money_job_billing_v1 has a row only then).
          ...(data.moneyOn && data.hasBilling
            ? [{ id: "billing", label: "Billing", content: <JobBilling jobId={job.id} jobNumber={job.number} /> }]
            : []),
          // Slice 5.6: money's Quoted vs actual, on a job made from a quote ('quotes', Quotes required on).
          ...(data.moneyOn && data.quotesRequired && canQuote && data.agreed
            ? [{ id: "quoted-vs-actual", label: "Quoted vs actual", content: <QuotedVsActual jobId={job.id} jobNumber={job.number} /> }]
            : []),
        ]}
      />
      {asking === "recall" ? (
        <RecallDialog
          jobId={job.id}
          jobNumber={job.number}
          outOn={outPerson}
          onRecalled={() => {
            setAsking(null);
            reload();
          }}
          onClose={() => setAsking(null)}
        />
      ) : null}
      {asking === "unassign" ? (
        <ConfirmDialog
          title={`Take job ${job.number} off the schedule?`}
          message={<span>The job goes back to Open{assignment ? `, and ${assignment.person_name} is no longer booked for it` : ""}.</span>}
          confirmLabel="Take off schedule"
          cancelLabel="Keep it scheduled"
          busyLabel="Taking off…"
          busy={busy}
          onConfirm={() => void run("unassign")}
          onCancel={() => setAsking(null)}
        >
          {error ? <ErrorBox error={error} /> : null}
        </ConfirmDialog>
      ) : null}
      {asking === "cancel" ? (
        <ConfirmDialog
          title={`Cancel job ${job.number}?`}
          message={
            <div className="flex flex-col gap-4">
              <span>
                {scheduled ? "It comes off the schedule, and the job" : "The job"} stays in the list, marked Cancelled. It can't be changed after this.
              </span>
              <Field id="cancel-reason" label="Reason (optional)" value={reason} onChange={(e) => setReason(e.target.value)} />
            </div>
          }
          confirmLabel="Cancel job"
          cancelLabel="Keep job"
          busyLabel="Cancelling…"
          busy={busy}
          onConfirm={() => void run("cancel")}
          onCancel={() => setAsking(null)}
        >
          {error ? <ErrorBox error={error} /> : null}
        </ConfirmDialog>
      ) : null}
    </>
  );
}
