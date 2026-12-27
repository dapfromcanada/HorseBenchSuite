import { useState } from "react";
import { SelectField } from "@/components/app/ChoiceFields";
import { Field } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { Note } from "./parts";
import {
  checkPartQty,
  onJobWords,
  PART_WORDS,
  partRows,
  partsNoneWords,
  usedWords,
  type PacketParts,
  type PartRow,
  type PartUsed,
} from "./rules";

/**
 * The tablet job page's "Parts" tab (jobs SPEC Phase 3; inventory SPEC "Tablet piece"): the parts
 * the office put on the job, each with a "Used" box, then "Add part" from the shop's parts list.
 * Everything is saved on the tablet through shell's offline store (setPartUsed: one line per part,
 * its id kept, so the check-in lands it exactly once). Shown only when the packet has `parts`
 * (the inventory add-on is on). After Finish: read-only, "Used: 4 L".
 *
 * save(itemId, qty): qty null removes the part's line. Returns false when the store refused (the
 * page shows the error box).
 */
export function TabletPartsTab({
  parts,
  used,
  locked,
  busy,
  save,
  workOrder = false,
}: {
  parts: PacketParts;
  used: PartUsed[];
  locked: boolean;
  busy: boolean;
  save: (itemId: string, qty: number | null) => Promise<boolean>;
  /** Explore #10: a work order's packet says "3 on this work order". */
  workOrder?: boolean;
}) {
  const rows = partRows(parts, used);
  const shown = new Set(rows.map((r) => r.item_id));
  const choices = parts.list.filter((l) => !shown.has(l.item_id));
  const [addItem, setAddItem] = useState("");
  const [addQty, setAddQty] = useState("");
  const [addProblem, setAddProblem] = useState<string | null>(null);
  const [partProblem, setPartProblem] = useState<string | null>(null);

  const onAdd = async () => {
    const item = parts.list.find((l) => l.item_id === addItem);
    if (!item) {
      setPartProblem("Choose a part.");
      return;
    }
    setPartProblem(null);
    const c = checkPartQty(addQty, item.unit, item.part_number);
    const problem = c.problem ?? (c.qty === null ? PART_WORDS.moreThan0 : null);
    setAddProblem(problem);
    if (problem || c.qty === null) return;
    if (await save(item.item_id, c.qty)) {
      setAddItem("");
      setAddQty("");
    }
  };

  return (
    <div className="flex flex-col gap-6" data-testid="tablet-parts">
      {rows.length ? (
        <ul className="m-0 flex list-none flex-col gap-4 p-0">
          {rows.map((r) => (
            <PartLine key={r.item_id} row={r} locked={locked} busy={busy} save={save} workOrder={workOrder} />
          ))}
        </ul>
      ) : (
        <Note>{partsNoneWords(workOrder)}</Note>
      )}
      {locked || choices.length === 0 ? null : (
        <div className="flex flex-wrap items-end gap-3" data-testid="tablet-part-add">
          <SelectField
            id="part-add-item"
            label="Part"
            placeholder="Choose a part"
            options={choices.map((l) => ({ value: l.item_id, label: `${l.part_number} · ${l.name}` }))}
            value={addItem}
            onChange={(e) => setAddItem(e.target.value)}
            error={partProblem}
          />
          <Field id="part-add-qty" label="Used" inputMode="decimal" value={addQty} onChange={(e) => setAddQty(e.target.value)} error={addProblem} />
          <Button variant="neutral" onClick={() => void onAdd()} disabled={busy}>
            Add part
          </Button>
        </div>
      )}
    </div>
  );
}

function PartLine({
  row,
  locked,
  busy,
  save,
  workOrder,
}: {
  row: PartRow;
  locked: boolean;
  busy: boolean;
  save: (itemId: string, qty: number | null) => Promise<boolean>;
  workOrder: boolean;
}) {
  const [text, setText] = useState(row.used === null ? "" : String(row.used));
  const [problem, setProblem] = useState<string | null>(null);
  const onSave = async () => {
    const c = checkPartQty(text, row.unit, row.part_number);
    setProblem(c.problem);
    if (c.problem) return;
    await save(row.item_id, c.qty);
  };
  const facts = [
    row.onJob !== null ? onJobWords(row.onJob, row.unit, workOrder) : null,
    locked && row.used !== null ? usedWords(row.used, row.unit) : null,
  ].filter(Boolean);
  return (
    <li data-testid="tablet-part-row" data-part={row.part_number} className="flex flex-col gap-3 rounded-card border border-border bg-surface p-4">
      <div className="flex flex-col gap-1">
        <span className="text-body font-semibold text-text">
          {row.part_number}
          {row.name ? ` · ${row.name}` : ""}
        </span>
        {facts.length ? <span className="text-note text-text-muted">{facts.join(" · ")}</span> : null}
      </div>
      {locked ? null : (
        <div className="flex flex-wrap items-end gap-3">
          <Field
            id={`part-used-${row.item_id}`}
            label="Used"
            inputMode={row.unit === "each" ? "numeric" : "decimal"}
            value={text}
            onChange={(e) => setText(e.target.value)}
            error={problem}
            hint={row.unit === "each" ? undefined : row.unit}
          />
          <Button variant="neutral" onClick={() => void onSave()} disabled={busy}>
            Save
          </Button>
        </div>
      )}
      {!locked && row.used !== null ? <span className="text-note text-text-muted" data-testid="tablet-part-used">{usedWords(row.used, row.unit)}</span> : null}
    </li>
  );
}

