import { useCallback, useEffect, useState } from "react";
import { useNavigate, useParams } from "react-router";
import { useFrame } from "@/components/app/AppFrame";
import { CheckboxField, SelectField } from "@/components/app/ChoiceFields";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { DetailPage } from "@/components/app/DetailPage";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { ListCard, ListCards, ListCell, ListTable } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { ToBuyTab, WorkOrderParts } from "@modules/inventory/ui";
import { OutsideBilling } from "@modules/money/ui";
import { WorkOrderScans } from "@modules/stations/ui";
import { DocumentsTab } from "./Documents";
import { centsWords, readDollars } from "./Permits";
import {
  dateWords,
  db,
  JOB_COLUMNS,
  kindWords,
  loadAssignments,
  loadDocuments,
  loadModuleOn,
  loadNames,
  loadChangeOrderLabel,
  loadPersonNames,
  loadSeesCost,
  loadTimeLines,
  loadVendorCost,
  loadVendors,
  loadWaitsFor,
  loadWarnings,
  loadWorkOrderCheckouts,
  loadWorkOrderPeople,
  loadWorkOrders,
  loadWorkOrdersOn,
  must,
  saveError,
  useAskBeforeLeaving,
  useBusiness,
  useCanBill,
  useCanChange,
  useCanSchedule,
  useLoad,
  type VendorOption,
  type AssignmentView,
  type DocumentRow,
  type JobRow,
  type Names,
  type TimeLine,
  type WorkOrderKind,
  type WorkOrderPeople,
  type WorkOrderRow,
} from "./data";
import { Note, NotReady, WarningBox } from "./parts";
import { WorkOrderCrew } from "./WorkOrderCrew";
import { paths } from "./paths";
import { certsApply, certsToSave, clockWords, DOCUMENT_WORDS, KIND_LABELS, MESSAGES, minutesToWords, readHoursMinutes, splitMinutes, WORK_ORDER_WORDS, workOrderBadge, workOrderName } from "./rules";

/**
 * Work orders (Phase 5 slice 5.2, step 1; jobs SPEC "Slice 5.2"). Shown only while the business's
 * "Work orders" setting is on (jobs_work_orders_on, on by default); with it off the Job page looks
 * as it did before.
 *
 *   WorkOrdersTab   the Job page's "Work orders" tab: number, title, day, supervisor, crew, status
 *                   and warnings; "Add work order" (needs 'jobs').
 *   WorkOrderPage   /m/jobs/job/:jobId/work-orders/:number: what it needs, supervisor, crew, day and
 *                   time, notes, warnings in a yellow box; Edit, Cancel work order, Mark done ('jobs').
 *   WorkOrderForm   /m/jobs/job/:jobId/work-orders/new and .../:number/edit (jobs_save_work_order).
 *
 * Supervisor, crew and warnings come from scheduling's scheduling_work_order_v1 (slice 5.2 step 2).
 * If it can't be read, work order 1 falls back to the job's assignment and the others show "—".
 * Slice 5.3: each work order shows "Out on Tom Kowalczyk's tablet" while it's out
 * (jobs_work_order_checkout_v1) and its time (applied check-in time, jobs_field_work_v1); the Work
 * order page has a Time tab (person, day, time; lines waiting for review are marked) and, with
 * inventory on, a Parts tab (inventory's WorkOrderParts).
 * Slice 5.7: with inventory on, a To buy tab too (inventory's ToBuyTab); its lines make the to_buy
 * warning, which shows with the others.
 */

const dash = (v: string | null | undefined) => (v && v.trim() ? v : "—");

/** "Dec 21, 2026 at 8:30 AM" (explore #12: times one way), "Dec 21, 2026", or "—". */
function dayWords(w: Pick<WorkOrderRow, "work_on" | "start_time">): string {
  if (!w.work_on) return "—";
  return w.start_time ? `${dateWords(w.work_on)} at ${clockWords(w.start_time)}` : dateWords(w.work_on);
}

type People = Map<string, WorkOrderPeople> | null;

function supervisorOf(w: WorkOrderRow, assignment: AssignmentView | null | undefined, people: People): string {
  const p = people?.get(w.id);
  if (p) return dash(p.supervisor_name);
  return w.number === 1 && assignment ? assignment.person_name : "—";
}
function crewOf(w: WorkOrderRow, people: People): string {
  const names = people?.get(w.id)?.crew_names ?? [];
  return names.length ? names.join(", ") : "None";
}
/**
 * A work order's warnings, each "Warning: ...". Slice 5.4: jobs_work_order_warnings_v1 (certifications,
 * waits-for, permits) when it can be read; otherwise scheduling's, as in 5.2.
 */
function warningsOf(w: WorkOrderRow, assignment: AssignmentView | null | undefined, people: People, all?: Map<string, string[]> | null): string[] {
  if (all) return all.get(w.id) ?? [];
  if (!(w.status === "open" || w.status === "scheduled")) return [];
  const p = people?.get(w.id);
  if (p) return p.warnings ?? [];
  if (w.number !== 1 || !assignment) return [];
  return (assignment.problems ?? []).map((x) => `Warning: ${x}`);
}
/** Applied time on a work order, in words, or "—". */
function timeOf(w: WorkOrderRow, time: TimeLine[]): string {
  const total = time.filter((t) => t.work_order_id === w.id && !t.needs_review).reduce((s, t) => s + t.minutes, 0);
  return total ? minutesToWords(total) : "—";
}
/** "Out on Tom Kowalczyk's tablet", or null. */
function outOf(w: WorkOrderRow, out: Map<string, string> | null): string | null {
  const who = out?.get(w.id);
  return who ? `Out on ${who}'s tablet` : null;
}

/** "Outside" or "Client" for the work done by others; null for ours. */
const notOurs = (w: WorkOrderRow) => (w.kind && w.kind !== "ours" ? (KIND_LABELS[w.kind] ?? w.kind) : null);

type Extras = {
  people: People;
  out: Map<string, string> | null;
  time: TimeLine[];
  /** Slice 5.4: every warning per work order (null: fall back to scheduling's). */
  warnings: Map<string, string[]> | null;
  /** Slice 5.4: which work orders each one waits for. */
  waitsFor: Map<string, string[]>;
};

async function loadExtras(jobId: string, workOrderIds: string[]): Promise<Extras> {
  const [people, out, time, warnings, waitsFor] = await Promise.all([
    loadWorkOrderPeople(jobId),
    loadWorkOrderCheckouts(jobId),
    loadTimeLines(jobId).catch(() => [] as TimeLine[]),
    loadWarnings(jobId).catch(() => null),
    loadWaitsFor(workOrderIds).catch(() => new Map<string, string[]>()),
  ]);
  return { people, out, time, warnings, waitsFor };
}

/** The tab's extras (who, out, time, warnings); nothing until they arrive, never a wrong "not out". */
function useExtras(jobId: string, workOrderIds: string[]): Extras {
  const [x, setX] = useState<Extras>({ people: null, out: null, time: [], warnings: null, waitsFor: new Map() });
  const ids = workOrderIds.join(",");
  useEffect(() => {
    let live = true;
    loadExtras(jobId, ids ? ids.split(",") : []).then(
      (v) => {
        if (live) setX(v);
      },
      () => undefined,
    );
    return () => {
      live = false;
    };
  }, [jobId, ids]);
  return x;
}

/** "WO 2 Inspect slab, WO 3 Disconnect power", or "Nothing". */
function waitsForWords(w: WorkOrderRow, all: WorkOrderRow[], waitsFor: Map<string, string[]>): string {
  const ids = waitsFor.get(w.id) ?? [];
  const words = all.filter((x) => ids.includes(x.id)).map((x) => `WO ${x.number} ${x.title}`);
  return words.length ? words.join(", ") : "Nothing";
}

// ---------------------------------------------------------------- the Job page's tab

export function WorkOrdersTab({
  job,
  workOrders,
  assignment,
}: {
  job: JobRow;
  workOrders: WorkOrderRow[];
  assignment: AssignmentView | null | undefined;
}) {
  const canChange = useCanChange();
  const navigate = useNavigate();
  const { layout } = useFrame();
  const editable = job.status === "open" || job.status === "scheduled";
  const open = (w: WorkOrderRow) => void navigate(paths.workOrder(job.id, w.number));
  const { people, out, time, warnings: all } = useExtras(job.id, workOrders.map((w) => w.id));

  const rows =
    layout === "touch" ? (
      <ListCards>
        {workOrders.map((w) => {
          const b = workOrderBadge(w.status);
          const warnings = warningsOf(w, assignment, people, all);
          const outWords = outOf(w, out);
          const other = notOurs(w);
          return (
            <ListCard
              key={w.id}
              testId="work-order-row"
              title={`${w.number}. ${w.title}`}
              badge={<StatusBadge tone={b.tone} label={b.label} />}
              facts={
                <>
                  {other ? <span data-testid="work-order-kind">{other}. </span> : null}
                  {dayWords(w)}.{other ? null : <> Supervisor: {supervisorOf(w, assignment, people)}. Time: {timeOf(w, time)}.</>}
                  {outWords ? <span data-testid="work-order-out"> {outWords}.</span> : null}
                  {warnings.length ? (
                    <>
                      {" "}
                      <StatusBadge tone="todo" label="Warning" />
                    </>
                  ) : null}
                </>
              }
              actions={
                <Button variant="neutral" onClick={() => open(w)}>
                  Open
                </Button>
              }
            />
          );
        })}
      </ListCards>
    ) : (
      <ListTable head={["No.", "Title", "Kind", "Day", "Supervisor", "Crew", "Time", "Status", "Warnings"]}>
        {workOrders.map((w) => {
          const b = workOrderBadge(w.status);
          const warnings = warningsOf(w, assignment, people, all);
          const outWords = outOf(w, out);
          const other = notOurs(w);
          return (
            <tr key={w.id} data-testid="work-order-row" className="cursor-pointer hover:bg-surface" onClick={() => open(w)}>
              <ListCell>{w.number}</ListCell>
              <ListCell>
                <a
                  href={paths.workOrder(job.id, w.number)}
                  className="text-link underline"
                  onClick={(e) => {
                    e.preventDefault();
                    open(w);
                  }}
                >
                  {w.title}
                </a>
              </ListCell>
              <ListCell>
                <span data-testid="work-order-kind">{other ?? KIND_LABELS.ours}</span>
              </ListCell>
              <ListCell>{dayWords(w)}</ListCell>
              <ListCell>{other ? "—" : supervisorOf(w, assignment, people)}</ListCell>
              <ListCell>{other ? "—" : crewOf(w, people)}</ListCell>
              <ListCell>{other ? "—" : timeOf(w, time)}</ListCell>
              <ListCell>
                <StatusBadge tone={b.tone} label={b.label} />
                {outWords ? (
                  <span data-testid="work-order-out" className="mt-1 block text-small text-muted">
                    {outWords}
                  </span>
                ) : null}
              </ListCell>
              <ListCell>{warnings.length ? <StatusBadge tone="todo" label={warnings.length === 1 ? "1 warning" : `${warnings.length} warnings`} /> : "—"}</ListCell>
            </tr>
          );
        })}
      </ListTable>
    );

  return (
    <div className="flex flex-col gap-4" data-testid="job-work-orders">
      {canChange && editable ? (
        <div className="flex justify-end">
          <Button variant="main" onClick={() => void navigate(paths.addWorkOrder(job.id))}>
            Add work order
          </Button>
        </div>
      ) : null}
      {rows}
    </div>
  );
}

// ---------------------------------------------------------------- the Work order page

type PageData = {
  job: JobRow;
  workOrder: WorkOrderRow;
  count: number;
  names: Names;
  assignment: AssignmentView | null | undefined;
  extras: Extras;
  people: Map<string, string>;
  inventoryOn: boolean;
  /** Slice 5.4: the job's work orders (for Waits for) and this work order's documents. */
  all: WorkOrderRow[];
  documents: DocumentRow[];
  /** Slice 5.4: outside work's vendor name, and its cost (undefined: not allowed to see costs). */
  vendorName: string | null;
  vendorCost: number | null | undefined;
  /** Slice 5.5: "CO-1" when a change order added it (money's; only with 'quotes'), else null. */
  changeOrder: string | null;
  /** Slice 5.6: money's "Billing" tab on an outside work order shows only while money is on. */
  moneyOn: boolean;
  /** Stations' "Scans" tab (overseer 2027-01-01) shows only while the Stations add-on is on. */
  stationsOn: boolean;
};

async function loadOne(jobId: string, number: number): Promise<PageData | null> {
  const list = await loadWorkOrders(jobId);
  const [j, names, assignments, on, extras, inventoryOn, documents, moneyOn, stationsOn] = await Promise.all([
    db().from("jobs").select(JOB_COLUMNS).eq("id", jobId).maybeSingle(),
    loadNames(),
    loadAssignments([jobId]),
    loadWorkOrdersOn(),
    loadExtras(jobId, list.map((w) => w.id)),
    loadModuleOn("inventory"),
    loadDocuments(jobId).catch(() => [] as DocumentRow[]),
    loadModuleOn("money"),
    loadModuleOn("stations"),
  ]);
  const job = must(j) as JobRow | null;
  const workOrder = list.find((w) => w.number === number);
  if (!job || !workOrder || !on) return null;
  let vendorName: string | null = null;
  let vendorCost: number | null | undefined;
  if (workOrder.kind === "outside") {
    const [vendors, seesCost] = await Promise.all([loadVendors().catch(() => [] as VendorOption[]), loadSeesCost()]);
    vendorName = vendors.find((v) => v.id === workOrder.vendor_id)?.name ?? null;
    vendorCost = seesCost ? await loadVendorCost(workOrder.id) : undefined;
  }
  const ids = [...new Set(extras.time.filter((t) => t.work_order_id === workOrder.id).map((t) => t.user_id))];
  const [people, changeOrder] = await Promise.all([loadPersonNames(ids), loadChangeOrderLabel(workOrder.change_order_id)]);
  return {
    job,
    workOrder,
    count: list.length,
    names,
    assignment: assignments ? (assignments.get(jobId) ?? null) : undefined,
    extras,
    people,
    inventoryOn,
    all: list,
    documents: documents.filter((d) => d.work_order_id === workOrder.id || d.work_order_id === null),
    vendorName,
    vendorCost,
    changeOrder,
    moneyOn,
    stationsOn,
  };
}

export function WorkOrderPage() {
  const { jobId = "", number = "" } = useParams();
  const n = Number(number);
  const load = useCallback(() => loadOne(jobId, n), [jobId, n]);
  const { state, reload, refresh } = useLoad(load, "WORK-ORDER", "Work order", "We couldn't find that work order.");
  if (state.status !== "ready") return <NotReady title="Work order" testId="screen-work-order" state={state} reload={() => void reload()} />;
  return <WorkOrderView data={state.data} reload={() => void reload()} refresh={() => void refresh()} />;
}

function WorkOrderView({ data, reload, refresh }: { data: PageData; reload: () => void; refresh: () => void }) {
  const { job, workOrder: w, names, assignment, extras, people, inventoryOn, all, documents, vendorName, vendorCost } = data;
  const canChange = useCanChange();
  const canBill = useCanBill();
  const canSchedule = useCanSchedule();
  const navigate = useNavigate();
  const business = useBusiness();
  const [asking, setAsking] = useState<null | "cancel" | "done">(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);

  const title = `Job ${job.number}, ${workOrderName(w.number).toLowerCase()}`;
  const b = workOrderBadge(w.status);
  const editable = (w.status === "open" || w.status === "scheduled") && (job.status === "open" || job.status === "scheduled");
  const warnings = warningsOf(w, assignment, extras.people, extras.warnings);
  const outWords = outOf(w, extras.out);
  const other = notOurs(w);
  const lines = extras.time.filter((t) => t.work_order_id === w.id);

  const run = async (what: "cancel" | "done") => {
    if (busy) return;
    setBusy(true);
    setError(null);
    const code = what === "cancel" ? "WORK-ORDER-CANCEL" : "WORK-ORDER-DONE";
    try {
      const { error: e } = await db().rpc(what === "cancel" ? "jobs_cancel_work_order" : "jobs_mark_work_order_done", { work_order_id: w.id });
      if (e) {
        setError(saveError(e, "work order", code, title, business));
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
  const ask = (what: "cancel" | "done") => {
    setError(null);
    setAsking(what);
  };

  const details = (
    <div className="flex flex-col gap-4">
      <WarningBox warnings={warnings} testId="work-order-warnings" />
      {/* Slice 5.2 gap (overseer 2026-12-23): pick the supervisor and crew, ours only, with 'schedule'. */}
      {canSchedule && editable && !other ? (
        <WorkOrderCrew workOrder={w} people={extras.people?.get(w.id)} title={title} onChanged={refresh} />
      ) : null}
      <p data-testid="work-order-notes" className="m-0 whitespace-pre-wrap wrap-anywhere text-body text-text">
        {w.notes ?? "No notes."}
      </p>
    </div>
  );

  return (
    <>
      <DetailPage
        title={title}
        badge={<StatusBadge tone={b.tone} label={b.label} />}
        testId="screen-work-order"
        actions={
          canChange && editable ? (
            <>
              <Button variant="neutral" onClick={() => ask("cancel")}>
                Cancel work order
              </Button>
              <Button variant="neutral" onClick={() => void navigate(paths.editWorkOrder(job.id, w.number))}>
                Edit work order
              </Button>
              <Button variant="main" onClick={() => ask("done")}>
                Mark done
              </Button>
            </>
          ) : null
        }
        facts={[
          {
            label: "Job",
            value: (
              <a
                href={paths.job(job.id)}
                className="text-link underline"
                onClick={(e) => {
                  e.preventDefault();
                  void navigate(paths.job(job.id));
                }}
              >
                Job {job.number}
              </a>
            ),
          },
          { label: "Title", value: w.title },
          ...(data.changeOrder ? [{ label: "Added by", value: <span data-testid="work-order-change-order">From {data.changeOrder}</span> }] : []),
          { label: "Kind", value: <span data-testid="work-order-kind">{other ?? KIND_LABELS.ours}</span> },
          ...(other
            ? []
            : [
                { label: "Certifications needed", value: kindWords(names, w.required_kind_ids) },
                { label: "Supervisor", value: supervisorOf(w, assignment, extras.people) },
                { label: "Crew", value: crewOf(w, extras.people) },
              ]),
          ...(w.kind === "outside"
            ? [
                { label: "Vendor", value: <span data-testid="work-order-vendor">{vendorName ?? "None yet"}</span> },
                ...(vendorCost !== undefined
                  ? [{ label: "Vendor cost", value: <span data-testid="work-order-vendor-cost">{vendorCost === null ? "—" : centsWords(vendorCost)}</span> }]
                  : []),
                { label: "Quote good until", value: w.vendor_quote_good_until ? dateWords(w.vendor_quote_good_until) : "—" },
              ]
            : []),
          { label: "Waits for", value: <span data-testid="work-order-waits-for">{waitsForWords(w, all, extras.waitsFor)}</span> },
          ...(outWords ? [{ label: "Tablet", value: <span data-testid="work-order-out">{outWords}</span> }] : []),
          { label: "Day", value: dayWords(w) },
          { label: "Expected time", value: dash(minutesToWords(w.expected_minutes)) },
        ]}
        tabs={[
          { id: "details", label: "Details", content: details },
          ...(other ? [] : [{ id: "time", label: "Time", content: <TimeList lines={lines} people={people} /> }]),
          {
            id: "documents",
            label: "Documents",
            content: <DocumentsTab jobId={job.id} workOrderId={w.id} documents={documents} canAdd={canChange} title={title} onAdded={refresh} />,
          },
          ...(inventoryOn && !other
            ? [
                {
                  id: "parts",
                  label: "Parts",
                  content: (
                    <WorkOrderParts
                      workOrderId={w.id}
                      workOrderNumber={w.number}
                      jobNumber={job.number}
                      status={w.status}
                      outOn={extras.out?.get(w.id) ?? null}
                      // Explore #6 (inventory's note 2026-12-27): refresh quietly, as To buy does.
                      // reload remounted the page, went back to Details and lost inventory's
                      // "Saved. Count this part: ..." sentence.
                      onChanged={refresh}
                    />
                  ),
                },
                // Slice 5.7: inventory's to-buy list for this work order; a save can change the
                // to_buy warning, so the page reloads quietly.
                {
                  id: "to-buy",
                  label: "To buy",
                  content: (
                    <ToBuyTab workOrderId={w.id} workOrderNumber={w.number} jobNumber={job.number} status={w.status} onChanged={refresh} />
                  ),
                },
              ]
            : []),
          // Slice 5.6: money's "Bill as" and actual cost (mail 2026-12-22), outside work orders only,
          // for people with 'billing' while money is on.
          ...(data.moneyOn && canBill && w.kind === "outside"
            ? [{ id: "billing", label: "Billing", content: <OutsideBilling workOrderId={w.id} workOrderNumber={w.number} kind={w.kind} /> }]
            : []),
          // Stations' scans of this work order (station, person, time), newest first, while Stations is
          // on (overseer 2027-01-01). Stations' view decides who sees which: a tech only their own.
          ...(data.stationsOn ? [{ id: "scans", label: "Scans", content: <WorkOrderScans workOrderId={w.id} /> }] : []),
        ]}
      />
      {asking === "cancel" ? (
        <ConfirmDialog
          title={`Cancel ${workOrderName(w.number).toLowerCase()}?`}
          message={<span>It stays on the job, marked Cancelled. It can't be changed after this.</span>}
          confirmLabel="Cancel work order"
          cancelLabel="Keep work order"
          busyLabel="Cancelling…"
          busy={busy}
          onConfirm={() => void run("cancel")}
          onCancel={() => setAsking(null)}
        >
          {error ? <ErrorBox error={error} /> : null}
        </ConfirmDialog>
      ) : null}
      {asking === "done" ? (
        <ConfirmDialog
          title={`Mark ${workOrderName(w.number).toLowerCase()} done?`}
          message={<span>It can't be changed after this. The job's last open work order is finished with the job's own Mark done.</span>}
          confirmLabel="Mark done"
          cancelLabel="Not yet"
          busyLabel="Saving…"
          busy={busy}
          onConfirm={() => void run("done")}
          onCancel={() => setAsking(null)}
        >
          {error ? <ErrorBox error={error} /> : null}
        </ConfirmDialog>
      ) : null}
    </>
  );
}

/** The Work order page's Time tab: one row per line from the tablet (person, day, time). */
function TimeList({ lines, people }: { lines: TimeLine[]; people: Map<string, string> }) {
  const { layout } = useFrame();
  if (!lines.length) {
    return (
      <p data-testid="work-order-time" className="m-0 text-body text-muted">
        No time yet.
      </p>
    );
  }
  const who = (t: TimeLine) => people.get(t.user_id) ?? "Someone";
  const review = (t: TimeLine) => (t.needs_review ? <StatusBadge tone="todo" label="Needs review" /> : null);
  return (
    <div data-testid="work-order-time">
      {layout === "touch" ? (
        <ListCards>
          {lines.map((t) => (
            <ListCard
              key={t.item_id}
              testId="work-order-time-row"
              title={who(t)}
              badge={review(t)}
              facts={
                <>
                  {t.work_on ? dateWords(t.work_on) : "—"}. {minutesToWords(t.minutes)}.
                </>
              }
            />
          ))}
        </ListCards>
      ) : (
        <ListTable head={["Person", "Day", "Time", ""]}>
          {lines.map((t) => (
            <tr key={t.item_id} data-testid="work-order-time-row">
              <ListCell>{who(t)}</ListCell>
              <ListCell>{t.work_on ? dateWords(t.work_on) : "—"}</ListCell>
              <ListCell>{minutesToWords(t.minutes)}</ListCell>
              <ListCell>{review(t)}</ListCell>
            </tr>
          ))}
        </ListTable>
      )}
    </div>
  );
}

// ---------------------------------------------------------------- Add and Edit work order

type FormData = {
  job: JobRow;
  workOrder: WorkOrderRow | null;
  names: Names;
  all: WorkOrderRow[];
  waitsFor: string[];
  /** Slice 5.4: vendors to pick; the cost (undefined: not allowed to see costs). */
  vendors: VendorOption[];
  vendorCost: number | null | undefined;
};

export function WorkOrderForm() {
  const { jobId = "", number } = useParams();
  const n = number ? Number(number) : null;
  const title = n ? "Edit work order" : "Add work order";
  const canChange = useCanChange();
  const load = useCallback(async (): Promise<FormData | null> => {
    const [j, list, names, on] = await Promise.all([
      db().from("jobs").select(JOB_COLUMNS).eq("id", jobId).maybeSingle(),
      loadWorkOrders(jobId),
      loadNames(),
      loadWorkOrdersOn(),
    ]);
    const job = must(j) as JobRow | null;
    if (!job || !on) return null;
    const workOrder = n ? (list.find((w) => w.number === n) ?? null) : null;
    if (n && !workOrder) return null;
    const [waits, vendors, seesCost] = await Promise.all([
      workOrder ? loadWaitsFor([workOrder.id]).then((m) => m.get(workOrder.id) ?? []) : Promise.resolve([] as string[]),
      loadVendors(),
      loadSeesCost(),
    ]);
    const vendorCost = !seesCost ? undefined : workOrder ? await loadVendorCost(workOrder.id) : null;
    return { job, workOrder, names, all: list, waitsFor: waits, vendors, vendorCost };
  }, [jobId, n]);
  const { state, reload } = useLoad(load, "WORK-ORDER-FORM", title, "We couldn't find that work order.");
  if (!canChange) {
    return (
      <FormPage title={title} testId="screen-work-order-form">
        <FormMessage>{MESSAGES.changers} Ask your admin.</FormMessage>
      </FormPage>
    );
  }
  if (state.status !== "ready") return <NotReady title={title} testId="screen-work-order-form" state={state} reload={() => void reload()} />;
  return <WorkOrderFormView key={n ?? "new"} title={title} data={state.data} />;
}

function WorkOrderFormView({ title, data }: { title: string; data: FormData }) {
  const { job, workOrder: w, names, all } = data;
  const navigate = useNavigate();
  const business = useBusiness();
  const start = {
    kind: (w?.kind ?? "ours") as WorkOrderKind,
    waits: [...data.waitsFor].sort(),
    title: w?.title ?? "",
    workOn: w?.work_on ?? "",
    startTime: w?.start_time?.slice(0, 5) ?? "",
    notes: w?.notes ?? "",
    kinds: [...(w ? w.required_kind_ids : (names.required.get(job.job_type_id) ?? []))].sort(),
    ...splitMinutes(w?.expected_minutes),
    vendor: w?.vendor_id ?? "",
    cost: data.vendorCost === undefined || data.vendorCost === null ? "" : (data.vendorCost / 100).toFixed(2),
    goodUntil: w?.vendor_quote_good_until ?? "",
  };
  const seesCost = data.vendorCost !== undefined;
  const [name, setName] = useState(start.title);
  const [workOn, setWorkOn] = useState(start.workOn);
  const [startTime, setStartTime] = useState(start.startTime);
  const [notes, setNotes] = useState(start.notes);
  const [kinds, setKinds] = useState<string[]>(start.kinds);
  const [kind, setKind] = useState<WorkOrderKind>(start.kind);
  const [waits, setWaits] = useState<string[]>(start.waits);
  const [hours, setHours] = useState(start.hours);
  const [minutes, setMinutes] = useState(start.minutes);
  const [vendor, setVendor] = useState(start.vendor);
  const [cost, setCost] = useState(start.cost);
  const [goodUntil, setGoodUntil] = useState(start.goodUntil);
  const [touched, setTouched] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const dirty =
    name !== start.title || workOn !== start.workOn || startTime !== start.startTime || notes !== start.notes ||
    hours !== start.hours || minutes !== start.minutes || [...kinds].sort().join() !== start.kinds.join() ||
    kind !== start.kind || [...waits].sort().join() !== start.waits.join() ||
    vendor !== start.vendor || cost !== start.cost || goodUntil !== start.goodUntil;
  useAskBeforeLeaving(dirty && !busy);

  // Work order 1 of our own work follows the job's schedule; outside or client work has its own day.
  const first = w?.number === 1 && kind === "ours";
  const others = all.filter((x) => x.id !== w?.id);
  const titleProblem = name.trim() ? null : WORK_ORDER_WORDS.title;
  const time = first ? { minutes: null, problem: null } : readHoursMinutes(hours, minutes);
  const offered = names.kinds.filter((k) => !k.archived || kinds.includes(k.id));
  const outside = kind === "outside";
  const vendors = data.vendors.filter((v) => !v.archived || v.id === start.vendor);
  const cents = outside && seesCost ? readDollars(cost) : null;
  const costProblem = cents === undefined ? DOCUMENT_WORDS.dollars : null;
  const back = () => void navigate(w ? paths.workOrder(job.id, w.number) : paths.job(job.id));

  const save = async () => {
    if (busy) return;
    setTouched(true);
    setError(null);
    const problems = [titleProblem, time.problem, costProblem].filter((p): p is string => !!p);
    if (problems.length) {
      setError(makeError(`Fix these, then save again: ${problems.join(" ")}`, "WORK-ORDER-CHECK", title, business));
      return;
    }
    setBusy(true);
    try {
      const { error: e } = await db().rpc("jobs_save_work_order_plan", {
        work_order_id: w?.id ?? null,
        job_id: job.id,
        title: name.trim(),
        // Work order 1 follows the job's schedule (work_order_v1): its own day stays empty.
        work_on: first ? null : workOn || null,
        start_time: first ? null : startTime || null,
        expected_minutes: first ? null : time.minutes,
        notes: notes.trim() || null,
        // Second exploratory pass #6: certifications are for our own crew; outside and client save
        // none (and the database drops any a work order had when it becomes outside or client).
        kind_ids: certsToSave(kind, kinds),
        kind,
        waits_for_ids: waits,
        vendor_id: outside ? vendor || null : null,
        // Without see_cost nothing is sent, so the cost stays as it is.
        vendor_cost_cents: outside && seesCost ? (cents ?? null) : null,
        vendor_quote_good_until: outside ? goodUntil || null : null,
      });
      if (e) {
        setError(saveError(e, "work order", "WORK-ORDER-SAVE", title, business));
        return;
      }
      back();
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, "WORK-ORDER-SAVE-NETWORK", title, business));
    } finally {
      setBusy(false);
    }
  };

  return (
    <FormPage
      title={w ? `Edit job ${job.number}, ${workOrderName(w.number).toLowerCase()}` : `Add a work order to job ${job.number}`}
      testId="screen-work-order-form"
      onSubmit={() => void save()}
      actions={
        <>
          <Button variant="neutral" onClick={back} disabled={busy}>
            Cancel
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
            {busy ? "Saving…" : "Save work order"}
          </Button>
        </>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      <Field
        id="work-order-title"
        label="Title"
        hint="What this part of the job is, e.g. Rig and move."
        value={name}
        error={touched ? titleProblem : null}
        onChange={(e) => setName(e.target.value)}
        onBlur={() => setTouched(true)}
      />
      <SelectField
        id="work-order-kind"
        label="Kind"
        hint="Ours: our crew does it on a tablet. Outside: a contractor does it. Client: the customer does it. The office marks outside and client work done."
        placeholder="Choose a kind"
        options={(["ours", "outside", "client"] as const).map((k) => ({ value: k, label: KIND_LABELS[k] }))}
        value={kind}
        onChange={(e) => setKind((e.target.value || "ours") as WorkOrderKind)}
      />
      {outside ? (
        <>
          <SelectField
            id="work-order-vendor"
            label="Vendor"
            hint="Who does this work. Vendors are kept in Settings, Vendors."
            placeholder="Choose a vendor"
            options={vendors.map((v) => ({ value: v.id, label: v.archived ? `${v.name} (archived)` : v.name }))}
            value={vendor}
            onChange={(e) => setVendor(e.target.value)}
          />
          <span className="flex flex-wrap gap-3">
            {seesCost ? (
              <Field
                id="work-order-vendor-cost"
                label="Vendor cost (optional)"
                inputMode="decimal"
                value={cost}
                error={touched ? costProblem : null}
                onChange={(e) => setCost(e.target.value)}
                onBlur={() => setTouched(true)}
              />
            ) : null}
            <Field id="work-order-good-until" label="Quote good until (optional)" type="date" value={goodUntil} onChange={(e) => setGoodUntil(e.target.value)} />
          </span>
        </>
      ) : null}
      {certsApply(kind) ? (
        <fieldset className="m-0 flex flex-col gap-3 border-0 p-0" data-testid="work-order-certifications">
          <legend className="mb-2 text-body font-medium text-text">Certifications needed</legend>
          {offered.length === 0 ? (
            <Note>No certification types yet.</Note>
          ) : (
            offered.map((k) => (
              <CheckboxField
                key={k.id}
                id={`wo-kind-${k.id}`}
                label={k.archived ? `${k.name} (archived)` : k.name}
                checked={kinds.includes(k.id)}
                onChange={(e) => setKinds((list) => (e.target.checked ? [...list, k.id] : list.filter((x) => x !== k.id)))}
              />
            ))
          )}
          <Note>Starts with the job type's list. A missing certification shows as a warning; it never stops the work.</Note>
        </fieldset>
      ) : null}
      {first ? (
        <Note>Work order 1's day, start time and expected time come from the job's schedule.</Note>
      ) : (
        <>
          <span className="flex flex-wrap gap-3">
            <Field id="work-order-day" label="Day (optional)" type="date" value={workOn} onChange={(e) => setWorkOn(e.target.value)} />
            <Field id="work-order-time" label="Start time (optional)" type="time" value={startTime} onChange={(e) => setStartTime(e.target.value)} />
          </span>
          <span className="flex flex-wrap gap-3">
            <Field
              id="work-order-hours"
              label="Expected time: hours"
              inputMode="numeric"
              value={hours}
              error={touched ? time.problem : null}
              onChange={(e) => setHours(e.target.value)}
              onBlur={() => setTouched(true)}
            />
            <Field id="work-order-minutes" label="Minutes" inputMode="numeric" value={minutes} onChange={(e) => setMinutes(e.target.value)} onBlur={() => setTouched(true)} />
          </span>
        </>
      )}
      <fieldset className="m-0 flex flex-col gap-3 border-0 p-0" data-testid="work-order-waits-for">
        <legend className="mb-2 text-body font-medium text-text">Waits for</legend>
        {others.length === 0 ? (
          <Note>No other work orders on this job yet.</Note>
        ) : (
          others.map((x) => (
            <CheckboxField
              key={x.id}
              id={`wo-waits-${x.number}`}
              label={`WO ${x.number} ${x.title}`}
              checked={waits.includes(x.id)}
              onChange={(e) => setWaits((list) => (e.target.checked ? [...list, x.id] : list.filter((y) => y !== x.id)))}
            />
          ))
        )}
        <Note>Taking it out or marking it done before these are done shows a warning; it never stops the work.</Note>
      </fieldset>
      <Field id="work-order-notes" label="Notes (optional)" value={notes} onChange={(e) => setNotes(e.target.value)} />
    </FormPage>
  );
}
