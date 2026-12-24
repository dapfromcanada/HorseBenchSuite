import { useRef, useState } from "react";
import { SelectField } from "@/components/app/ChoiceFields";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field } from "@/components/app/FormPage";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { db, saveError, useMe, type Location } from "./data";
import { checkMove, MESSAGES, qtyWords, type Part, OneAtATime } from "./rules";

/**
 * Move stock (slice 5.8, the Part page, people with `stock`): the part is fixed; From, To, How
 * many, Note (optional). A truck is just a location, so this is how parts go onto and off a truck.
 * Saved by inventory_move_stock as one move (two rows, one move id). Moving more than From holds is
 * saved, and the database's sentence ("Saved. Count this part: Shop now shows -2 of SK-220.") goes
 * back to the page in onSaved. Any refusal shows in the error box and the dialog stays open.
 */
export function MoveStockDialog({
  part,
  locations,
  onSaved,
  onClose,
}: {
  part: Part;
  locations: Location[];
  onSaved: (sentence: string | null) => void;
  onClose: () => void;
}) {
  const { business } = useMe();
  const active = locations.filter((l) => !l.archived);
  // From: where the part is kept (the most first), else the first location; To: the next one.
  const kept = [...part.places].filter((p) => active.some((l) => l.id === p.locationId)).sort((a, b) => b.onHand - a.onHand);
  const firstFrom = kept[0]?.locationId ?? active[0]?.id ?? "";
  const [fromId, setFromId] = useState(firstFrom);
  const [toId, setToId] = useState(active.find((l) => l.id !== firstFrom)?.id ?? "");
  const [qty, setQty] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const title = `Move stock: ${part.part_number}`;
  const code = "PART-MOVE";
  const onHandThere = part.places.find((p) => p.locationId === fromId)?.onHand ?? 0;
  const unitLabel = part.unit === "each" ? "" : ` (${part.unit})`;
  const options = active.map((l) => ({ value: l.id, label: l.name }));

  // One save at a time: a second click in the same instant does nothing (click-through E8).
  const gate = useRef(new OneAtATime());
  const save = async () => {
    if (busy) return;
    setError(null);
    if (!active.length) {
      setError(makeError(MESSAGES.noLocation, `${code}-CHECK`, title, business));
      return;
    }
    const c = checkMove(qty, part.unit, part.part_number, fromId, toId);
    if (c.problem !== undefined) {
      setError(makeError(c.problem, `${code}-CHECK`, title, business));
      return;
    }
    setBusy(true);
    try {
      const { data, error: e } = await db().rpc("inventory_move_stock", {
        item_id: part.id,
        from_location_id: fromId,
        to_location_id: toId,
        qty: c.qty,
        note: note.trim() || undefined,
      });
      if (e) {
        setError(saveError(e, "move", code, title, business));
        return;
      }
      onSaved(typeof data === "string" && data ? data : null);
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
        <div className="flex flex-col gap-4" data-testid="move-dialog">
          <SelectField
            id="move-from"
            label="From"
            hint={fromId ? `On hand there now: ${qtyWords(onHandThere, part.unit)}` : undefined}
            placeholder="Choose a location"
            options={options}
            value={fromId}
            onChange={(e) => setFromId(e.target.value)}
          />
          <SelectField id="move-to" label="To" placeholder="Choose a location" options={options} value={toId} onChange={(e) => setToId(e.target.value)} />
          <Field id="move-qty" label={`How many${unitLabel}`} inputMode="decimal" value={qty} onChange={(e) => setQty(e.target.value)} />
          <Field id="move-note" label="Note (optional)" value={note} onChange={(e) => setNote(e.target.value)} />
        </div>
      }
      confirmLabel="Move"
      busyLabel="Saving…"
      busy={busy}
      onConfirm={() => void gate.current.run(save)}
      onCancel={onClose}
    >
      {error ? <ErrorBox error={error} /> : null}
    </ConfirmDialog>
  );
}
