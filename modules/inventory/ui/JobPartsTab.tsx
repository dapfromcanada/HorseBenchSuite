import { useCallback, useRef, useState } from "react";
import { useFrame } from "@/components/app/AppFrame";
import { SelectField } from "@/components/app/ChoiceFields";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field } from "@/components/app/FormPage";
import { ListCard, ListCards } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { db, loadJobMoves, loadLocations, loadStock, saveError, shelfWordsAfter, useCanStock, useLoad, useMe, type Location } from "./data";
import { Cell, Note, ShelfNote, SmallTable } from "./parts";
import { checkQty, jobParts, jobPartsButtons, MESSAGES, moneyWords, partsFromRows, qtyWords, SCREEN_WORDS, type JobPart, type Part, OneAtATime } from "./rules";

type Data = { parts: JobPart[]; review: ReturnType<typeof jobParts>["review"]; stock: Part[]; locations: Location[] };
type Asking = null | "add" | "return" | "use";

/**
 * The Job page's "Parts" tab (SPEC "Screens": Job page piece), placed by jobs on its Job page
 * (agreed with jobs by mail, 2026-12-09). Jobs renders the tab button "Parts"; this is its body.
 *   One line per part on the job: allocated, used (with the price that day), returned, still on
 *   the job (inventory_job_parts_v1). Lines from a check-in that needs review are shown apart
 *   ("Needs review"): they moved no stock and aren't invoiced.
 *   Buttons (Admin and office; none while the job is out or cancelled, rules.ts jobPartsButtons):
 *     Add part     open or scheduled: a part, how many, from which location (inventory_allocate)
 *     Return       open, scheduled or done: back to the shelf (inventory_return)
 *     Record used  open, scheduled or done (a job done without a tablet): from the job's
 *                  allocation first, then the shelf (inventory_use)
 * The database checks every rule again, with its own words, in the dialog's error box.
 */
export function JobPartsTab({
  jobId,
  jobNumber,
  status,
  outOn,
  onChanged,
}: {
  jobId: string;
  jobNumber: number;
  /** The job's status: open, scheduled, checked_out, done, cancelled. */
  status: string;
  /** Admin or office (jobs' useCanChange()). Kept for jobs' call; the buttons now follow the
   * stock permission (useCanStock, slice 5.1), which starts from the same answer. */
  canChange: boolean;
  /** Whose tablet the job is out on, else null: no buttons while out. */
  outOn: string | null;
  /** Called after each save (jobs reloads its page quietly). */
  onChanged: () => void;
}) {
  const load = useCallback(async (): Promise<Data> => {
    const [moves, stock, locations] = await Promise.all([loadJobMoves({ jobId }), loadStock(), loadLocations()]);
    return { ...jobParts(moves), stock: partsFromRows(stock), locations };
  }, [jobId]);
  const { state, reload, refresh } = useLoad(load, "JOB-PARTS", `Job ${jobNumber}`, "We couldn't find this job's parts.");
  const { layout } = useFrame();
  const [asking, setAsking] = useState<Asking>(null);
  // After a save took a location below zero: the database's sentence (slice 5.8).
  const [shelf, setShelf] = useState<string | null>(null);
  const canStock = useCanStock();

  if (state.status === "loading") {
    return (
      <div data-testid="job-parts">
        <Note>Loading…</Note>
      </div>
    );
  }
  if (state.status === "failed") {
    return (
      <div data-testid="job-parts" className="flex flex-col gap-4">
        <ErrorBox error={state.error} />
        <div>
          <Button onClick={() => void reload()}>Try again</Button>
        </div>
      </div>
    );
  }
  const { parts, review, stock, locations } = state.data;
  const can = jobPartsButtons(status, canStock, outOn !== null);
  const used = (p: JobPart) =>
    p.used ? `${qtyWords(p.used, p.unit)}${p.prices.length ? ` at $${p.prices.map(moneyWords).join(", $")}` : ""}` : "";

  return (
    <div data-testid="job-parts" className="flex flex-col gap-6">
      <ShelfNote text={shelf} />
      {can.add || can.ret || can.use ? (
        <div className="flex flex-wrap gap-3">
          {can.ret && parts.some((p) => p.holding > 0) ? (
            <Button variant="neutral" onClick={() => setAsking("return")}>
              Return
            </Button>
          ) : null}
          {can.use ? (
            <Button variant="neutral" onClick={() => setAsking("use")}>
              Record used
            </Button>
          ) : null}
          {can.add ? (
            <Button variant="neutral" onClick={() => setAsking("add")}>
              Add part
            </Button>
          ) : null}
        </div>
      ) : null}

      {parts.length === 0 ? (
        <Note testId="job-parts-empty">{SCREEN_WORDS.noJobParts}</Note>
      ) : layout === "touch" ? (
        <ListCards>
          {parts.map((p) => (
            <ListCard
              key={p.itemId}
              testId="job-parts-card"
              title={p.partNumber}
              facts={
                <>
                  <div className="text-text">{p.name}</div>
                  {[
                    `Allocated ${qtyWords(p.allocated, p.unit)}`,
                    p.used ? `used ${used(p)}` : "",
                    p.returned ? `returned ${qtyWords(p.returned, p.unit)}` : "",
                    p.holding ? `on the job ${qtyWords(p.holding, p.unit)}` : "",
                  ]
                    .filter(Boolean)
                    .join(" · ")}
                </>
              }
            />
          ))}
        </ListCards>
      ) : (
        <SmallTable head={["Part number", "Name", "Allocated", "Used", "Returned", "On the job"]} right={[2, 3, 4, 5]} testId="job-parts-table">
          {parts.map((p) => (
            <tr key={p.itemId} data-testid="job-parts-row">
              <Cell>{p.partNumber}</Cell>
              <Cell>{p.name}</Cell>
              <Cell right>{qtyWords(p.allocated, p.unit)}</Cell>
              <Cell right>{used(p)}</Cell>
              <Cell right>{p.returned ? qtyWords(p.returned, p.unit) : ""}</Cell>
              <Cell right>{p.holding ? qtyWords(p.holding, p.unit) : ""}</Cell>
            </tr>
          ))}
        </SmallTable>
      )}

      {review.length ? (
        <div data-testid="job-parts-review" className="flex flex-col gap-3 rounded-card border border-border p-4">
          <div className="flex flex-wrap items-center gap-3">
            <h2 className="m-0 text-section font-semibold text-text">From the tablet</h2>
            <StatusBadge tone="danger" label="Needs review" />
          </div>
          <Note>{SCREEN_WORDS.reviewLines}</Note>
          <ul className="m-0 flex list-none flex-col gap-2 p-0">
            {review.map((m) => (
              <li key={m.move_id} data-testid="job-parts-review-line" className="text-body text-text">
                {m.part_number} {m.name}: {qtyWords(Number(m.qty), m.unit)}
              </li>
            ))}
          </ul>
        </div>
      ) : null}

      {asking ? (
        <JobPartDialog
          kind={asking}
          jobId={jobId}
          jobNumber={jobNumber}
          stock={stock}
          onJob={parts}
          locations={locations}
          onSaved={(sentence) => {
            setAsking(null);
            setShelf(sentence);
            void refresh();
            onChanged();
          }}
          onClose={() => setAsking(null)}
        />
      ) : null}
    </div>
  );
}

/** Add part / Return / Record used: a part, how many, and (Add part) from which location. */
function JobPartDialog({
  kind,
  jobId,
  jobNumber,
  stock,
  onJob,
  locations,
  onSaved,
  onClose,
}: {
  kind: Exclude<Asking, null>;
  jobId: string;
  jobNumber: number;
  stock: Part[];
  onJob: JobPart[];
  locations: Location[];
  onSaved: (sentence: string | null) => void;
  onClose: () => void;
}) {
  const { business } = useMe();
  const active = locations.filter((l) => !l.archived);
  const [itemId, setItemId] = useState("");
  const [qty, setQty] = useState("");
  const [locationId, setLocationId] = useState(active[0]?.id ?? "");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);

  const title =
    kind === "add" ? `Add a part to job ${jobNumber}` : kind === "return" ? `Return parts from job ${jobNumber}` : `Record parts used on job ${jobNumber}`;
  const code = kind === "add" ? "JOB-PARTS-ADD" : kind === "return" ? "JOB-PARTS-RETURN" : "JOB-PARTS-USE";

  // Return: only parts still on the job. Add and use: the business's active parts.
  const choices =
    kind === "return"
      ? onJob.filter((p) => p.holding > 0).map((p) => ({ value: p.itemId, label: `${p.partNumber}, ${p.name} (${qtyWords(p.holding, p.unit)} on the job)` }))
      : stock.filter((p) => !p.archived).map((p) => ({ value: p.id, label: `${p.part_number}, ${p.name} (${qtyWords(p.onHand, p.unit)} on hand)` }));
  const chosen = stock.find((p) => p.id === itemId) ?? null;
  const unit = chosen?.unit ?? onJob.find((p) => p.itemId === itemId)?.unit ?? "each";
  const partNumber = chosen?.part_number ?? onJob.find((p) => p.itemId === itemId)?.partNumber ?? "";

  // One save at a time: a second click in the same instant does nothing (click-through E8).
  const gate = useRef(new OneAtATime());
  const save = async () => {
    if (busy) return;
    setError(null);
    if (!itemId) {
      setError(makeError(SCREEN_WORDS.choosePart, `${code}-CHECK`, title, business));
      return;
    }
    const c = checkQty(qty, unit, partNumber);
    if (c.problem) {
      setError(makeError(c.problem, `${code}-CHECK`, title, business));
      return;
    }
    if (kind === "add" && !locationId) {
      setError(makeError(active.length ? SCREEN_WORDS.chooseLocation : MESSAGES.noLocation, `${code}-CHECK`, title, business));
      return;
    }
    setBusy(true);
    try {
      const { error: e } =
        kind === "add"
          ? await db().rpc("inventory_allocate", { job_id: jobId, item_id: itemId, qty: c.qty, location_id: locationId })
          : kind === "return"
            ? await db().rpc("inventory_return", { job_id: jobId, item_id: itemId, qty: c.qty })
            : await db().rpc("inventory_use", { job_id: jobId, lines: [{ item_id: itemId, qty: c.qty }] });
      if (e) {
        setError(saveError(e, "parts", code, title, business));
        return;
      }
      // A short shelf is saved and flagged now (slice 5.8): the database's sentence, if any.
      onSaved(kind === "return" ? null : await shelfWordsAfter(itemId, kind === "add" ? locationId : null));
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, `${code}-NETWORK`, title, business));
    } finally {
      setBusy(false);
    }
  };

  return (
    <ConfirmDialog
      title={title}
      message={
        <div className="flex flex-col gap-4" data-testid={`job-parts-${kind}`}>
          <SelectField id="job-part" label="Part" placeholder="Choose a part" options={choices} value={itemId} onChange={(e) => setItemId(e.target.value)} />
          <Field id="job-part-qty" label={unit === "each" ? "Quantity" : `Quantity (${unit})`} inputMode="decimal" value={qty} onChange={(e) => setQty(e.target.value)} />
          {kind === "add" ? (
            <SelectField
              id="job-part-location"
              label="From"
              placeholder="Choose a location"
              options={active.map((l) => ({ value: l.id, label: l.name }))}
              value={locationId}
              onChange={(e) => setLocationId(e.target.value)}
            />
          ) : null}
        </div>
      }
      confirmLabel={kind === "add" ? "Add part" : kind === "return" ? "Return" : "Record used"}
      busyLabel="Saving…"
      busy={busy}
      onConfirm={() => void gate.current.run(save)}
      onCancel={onClose}
    >
      {error ? <ErrorBox error={error} /> : null}
    </ConfirmDialog>
  );
}
