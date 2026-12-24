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
import {
  checkQty,
  jobParts,
  MESSAGES,
  moneyWords,
  partsFromRows,
  qtyWords,
  SCREEN_WORDS,
  workOrderPartsButton,
  type JobPart,
  type Part,
  OneAtATime,
} from "./rules";

type Data = { parts: JobPart[]; review: ReturnType<typeof jobParts>["review"]; stock: Part[]; locations: Location[] };

/**
 * The Work order page's Parts section (slice 5.3, SPEC "Slice 5.3"), placed by jobs on its Work
 * order page, like JobPartsTab on the Job page. Jobs renders the heading; this is the body.
 *   One line per part on this work order: allocated, used (with the price that day), returned,
 *   still on it (inventory_job_parts_v1, this work order's rows). Lines from a check-in that needs
 *   review are shown apart, as on the Job page.
 *   "Put parts on this work order" (needs 'stock'; none while it's out on a tablet, done or
 *   cancelled, rules.ts workOrderPartsButton): a part, how many, from which location
 *   (inventory_allocate_work_order). The database checks every rule again, with its own words.
 */
export function WorkOrderParts({
  workOrderId,
  workOrderNumber,
  jobNumber,
  status,
  outOn,
  onChanged,
}: {
  workOrderId: string;
  workOrderNumber: number;
  jobNumber: number;
  /** The work order's status: open, scheduled, done, cancelled. */
  status: string;
  /** Whose tablet the work order (or its job) is out on, else null: no button while out. */
  outOn: string | null;
  /** Called after each save (jobs reloads its page quietly). */
  onChanged: () => void;
}) {
  const load = useCallback(async (): Promise<Data> => {
    const [moves, stock, locations] = await Promise.all([loadJobMoves({ workOrderId }), loadStock(), loadLocations()]);
    return { ...jobParts(moves), stock: partsFromRows(stock), locations };
  }, [workOrderId]);
  const where = `Job ${jobNumber}, work order ${workOrderNumber}`;
  const { state, reload, refresh } = useLoad(load, "WO-PARTS", where, "We couldn't find this work order's parts.");
  const { layout } = useFrame();
  const [asking, setAsking] = useState(false);
  // After a save took a location below zero: the database's sentence (slice 5.8).
  const [shelf, setShelf] = useState<string | null>(null);
  const canStock = useCanStock();

  if (state.status === "loading") {
    return (
      <div data-testid="wo-parts">
        <Note>Loading…</Note>
      </div>
    );
  }
  if (state.status === "failed") {
    return (
      <div data-testid="wo-parts" className="flex flex-col gap-4">
        <ErrorBox error={state.error} />
        <div>
          <Button onClick={() => void reload()}>Try again</Button>
        </div>
      </div>
    );
  }
  const { parts, review, stock, locations } = state.data;
  const canPut = workOrderPartsButton(status, canStock, outOn !== null);
  const used = (p: JobPart) =>
    p.used ? `${qtyWords(p.used, p.unit)}${p.prices.length ? ` at $${p.prices.map(moneyWords).join(", $")}` : ""}` : "";

  return (
    <div data-testid="wo-parts" className="flex flex-col gap-6">
      <ShelfNote text={shelf} />
      {canPut ? (
        <div className="flex flex-wrap gap-3">
          <Button variant="neutral" data-testid="wo-parts-put" onClick={() => setAsking(true)}>
            {SCREEN_WORDS.putParts}
          </Button>
        </div>
      ) : null}

      {parts.length === 0 ? (
        <Note testId="wo-parts-empty">{SCREEN_WORDS.noWorkOrderParts}</Note>
      ) : layout === "touch" ? (
        <ListCards>
          {parts.map((p) => (
            <ListCard
              key={p.itemId}
              testId="wo-parts-card"
              title={p.partNumber}
              facts={
                <>
                  <div className="text-text">{p.name}</div>
                  {[
                    `Allocated ${qtyWords(p.allocated, p.unit)}`,
                    p.used ? `used ${used(p)}` : "",
                    p.returned ? `returned ${qtyWords(p.returned, p.unit)}` : "",
                    p.holding ? `on the work order ${qtyWords(p.holding, p.unit)}` : "",
                  ]
                    .filter(Boolean)
                    .join(" · ")}
                </>
              }
            />
          ))}
        </ListCards>
      ) : (
        <SmallTable head={["Part number", "Name", "Allocated", "Used", "Returned", "On the work order"]} right={[2, 3, 4, 5]} testId="wo-parts-table">
          {parts.map((p) => (
            <tr key={p.itemId} data-testid="wo-parts-row">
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
        <div data-testid="wo-parts-review" className="flex flex-col gap-3 rounded-card border border-border p-4">
          <div className="flex flex-wrap items-center gap-3">
            <h2 className="m-0 text-section font-semibold text-text">From the tablet</h2>
            <StatusBadge tone="danger" label="Needs review" />
          </div>
          <Note>{SCREEN_WORDS.reviewLines}</Note>
          <ul className="m-0 flex list-none flex-col gap-2 p-0">
            {review.map((m) => (
              <li key={m.move_id} data-testid="wo-parts-review-line" className="text-body text-text">
                {m.part_number} {m.name}: {qtyWords(Number(m.qty), m.unit)}
              </li>
            ))}
          </ul>
        </div>
      ) : null}

      {asking ? (
        <PutPartsDialog
          workOrderId={workOrderId}
          where={where}
          stock={stock}
          locations={locations}
          onSaved={(sentence) => {
            setAsking(false);
            setShelf(sentence);
            void refresh();
            onChanged();
          }}
          onClose={() => setAsking(false)}
        />
      ) : null}
    </div>
  );
}

/** Put parts on this work order: a part, how many, from which location. */
function PutPartsDialog({
  workOrderId,
  where,
  stock,
  locations,
  onSaved,
  onClose,
}: {
  workOrderId: string;
  where: string;
  stock: Part[];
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
  const title = SCREEN_WORDS.putParts;
  const code = "WO-PARTS-PUT";

  const choices = stock.filter((p) => !p.archived).map((p) => ({ value: p.id, label: `${p.part_number}, ${p.name} (${qtyWords(p.onHand, p.unit)} on hand)` }));
  const chosen = stock.find((p) => p.id === itemId) ?? null;
  const unit = chosen?.unit ?? "each";

  // One save at a time: a second click in the same instant does nothing (click-through E8).
  const gate = useRef(new OneAtATime());
  const save = async () => {
    if (busy) return;
    setError(null);
    if (!itemId) {
      setError(makeError(SCREEN_WORDS.choosePart, `${code}-CHECK`, where, business));
      return;
    }
    const c = checkQty(qty, unit, chosen?.part_number ?? "");
    if (c.problem) {
      setError(makeError(c.problem, `${code}-CHECK`, where, business));
      return;
    }
    if (!locationId) {
      setError(makeError(active.length ? SCREEN_WORDS.chooseLocation : MESSAGES.noLocation, `${code}-CHECK`, where, business));
      return;
    }
    setBusy(true);
    try {
      const { error: e } = await db().rpc("inventory_allocate_work_order", {
        work_order_id: workOrderId,
        item_id: itemId,
        qty: c.qty,
        location_id: locationId,
      });
      if (e) {
        setError(saveError(e, "parts", code, where, business));
        return;
      }
      // A short shelf is saved and flagged now (slice 5.8): the database's sentence, if any.
      onSaved(await shelfWordsAfter(itemId, locationId));
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, `${code}-NETWORK`, where, business));
    } finally {
      setBusy(false);
    }
  };

  return (
    <ConfirmDialog
      title={title}
      message={
        <div className="flex flex-col gap-4" data-testid="wo-parts-dialog">
          <SelectField id="wo-part" label="Part" placeholder="Choose a part" options={choices} value={itemId} onChange={(e) => setItemId(e.target.value)} />
          <Field id="wo-part-qty" label={unit === "each" ? "Quantity" : `Quantity (${unit})`} inputMode="decimal" value={qty} onChange={(e) => setQty(e.target.value)} />
          <SelectField
            id="wo-part-location"
            label="From"
            placeholder="Choose a location"
            options={active.map((l) => ({ value: l.id, label: l.name }))}
            value={locationId}
            onChange={(e) => setLocationId(e.target.value)}
          />
        </div>
      }
      confirmLabel="Add part"
      busyLabel="Saving…"
      busy={busy}
      onConfirm={() => void gate.current.run(save)}
      onCancel={onClose}
    >
      {error ? <ErrorBox error={error} /> : null}
    </ConfirmDialog>
  );
}
