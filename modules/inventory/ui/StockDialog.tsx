import { useRef, useState } from "react";
import { SelectField } from "@/components/app/ChoiceFields";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field } from "@/components/app/FormPage";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { db, saveError, useMe, type Location } from "./data";
import { checkCount, checkQty, countedWords, MESSAGES, qtyWords, SCREEN_WORDS, type Part, OneAtATime } from "./rules";

/**
 * Receive / Count (SPEC "Screens": Dialog). Qty and location; Count also needs a reason.
 *   Receive  "Receive SK-220": how many came in, into which location. Saves a `receive` move.
 *   Count    "Count SK-220": what is on the shelf at that location now, and why it changed. The
 *            screen saves the change (counted minus on hand there) as a `count` move, as the
 *            database keeps it; the hint shows on hand there now.
 * Count where the location is flagged "Count this part" (explore-phase5 #8): a count that matches on
 * hand is saved too (a change of 0, no reason needed) and clears the flag; after a count, the
 * page shows "Counted. 18 at Shop; the flag is cleared.".
 * Both are inserts into inventory_moves as the office; the database checks the rules again with
 * its own words ("Enter more than 0.", "Say why the count changed.", "Add a stock location
 * first."). Any refusal shows in the error box and the dialog stays open.
 */
export function StockDialog({
  kind,
  part,
  locations,
  onSaved,
  onClose,
}: {
  kind: "receive" | "count";
  part: Part;
  locations: Location[];
  /** After a count: the words to show ("Counted. 18 at Shop."); after a receive: null. */
  onSaved: (sentence: string | null) => void;
  onClose: () => void;
}) {
  const { business } = useMe();
  const active = locations.filter((l) => !l.archived);
  // The first location the part is kept in, else the first one (by name).
  const first = part.places.find((p) => active.some((l) => l.id === p.locationId))?.locationId ?? active[0]?.id ?? "";
  const [locationId, setLocationId] = useState(first);
  const [qty, setQty] = useState("");
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const title = kind === "receive" ? `Receive ${part.part_number}` : `Count ${part.part_number}`;
  const code = kind === "receive" ? "PART-RECEIVE" : "PART-COUNT";
  const place = part.places.find((p) => p.locationId === locationId);
  const onHandThere = place?.onHand ?? 0;
  const flagged = Boolean(place?.warning);
  const unitLabel = part.unit === "each" ? "" : ` (${part.unit})`;

  // One save at a time: a second click in the same instant does nothing (click-through E8).
  const gate = useRef(new OneAtATime());
  const save = async () => {
    if (busy) return;
    setError(null);
    if (!active.length) {
      setError(makeError(MESSAGES.noLocation, `${code}-CHECK`, title, business));
      return;
    }
    if (!locationId) {
      setError(makeError(SCREEN_WORDS.chooseLocation, `${code}-CHECK`, title, business));
      return;
    }
    let row: { item_id: string; kind: string; qty: number; location_id: string; reason?: string | null };
    let sentence: string | null = null;
    if (kind === "receive") {
      const c = checkQty(qty, part.unit, part.part_number);
      if (c.problem) {
        setError(makeError(c.problem, `${code}-CHECK`, title, business));
        return;
      }
      row = { item_id: part.id, kind, qty: c.qty, location_id: locationId };
    } else {
      const c = checkCount(qty, onHandThere, part.unit, part.part_number, reason, flagged);
      if (c.problem) {
        setError(makeError(c.problem, `${code}-CHECK`, title, business));
        return;
      }
      row = { item_id: part.id, kind, qty: c.change, location_id: locationId, reason: c.reason || null };
      const placeName = active.find((l) => l.id === locationId)?.name ?? "";
      sentence = countedWords(onHandThere + c.change, part.unit, placeName, flagged);
    }
    setBusy(true);
    try {
      const { error: e } = await db().from("inventory_moves").insert(row);
      if (e) {
        setError(saveError(e, kind === "receive" ? "stock received" : "count", code, title, business));
        return;
      }
      onSaved(sentence);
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
        <div className="flex flex-col gap-4" data-testid={`${kind}-dialog`}>
          <SelectField
            id="stock-location"
            label="Location"
            placeholder="Choose a location"
            options={active.map((l) => ({ value: l.id, label: l.name }))}
            value={locationId}
            onChange={(e) => setLocationId(e.target.value)}
          />
          {kind === "receive" ? (
            <Field id="stock-qty" label={`Quantity received${unitLabel}`} inputMode="decimal" value={qty} onChange={(e) => setQty(e.target.value)} />
          ) : (
            <>
              <Field
                id="stock-qty"
                label={`Counted on the shelf${unitLabel}`}
                hint={`On hand there now: ${qtyWords(onHandThere, part.unit)}`}
                inputMode="decimal"
                value={qty}
                onChange={(e) => setQty(e.target.value)}
              />
              <Field id="stock-reason" label="Reason" value={reason} onChange={(e) => setReason(e.target.value)} />
            </>
          )}
        </div>
      }
      confirmLabel={kind === "receive" ? "Receive" : "Save count"}
      busyLabel="Saving…"
      busy={busy}
      onConfirm={() => void gate.current.run(save)}
      onCancel={onClose}
    >
      {error ? <ErrorBox error={error} /> : null}
    </ConfirmDialog>
  );
}

