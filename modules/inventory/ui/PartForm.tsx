import { useCallback, useRef, useState } from "react";
import { useNavigate, useParams } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormMessage, FormPage, ReadOnlyField } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { db, loadSeesCost, loadStock, must, saveError, useAskBeforeLeaving, useLoad, useMe } from "./data";
import { NotReady } from "./parts";
import { paths } from "./paths";
import { checkPart, moneyWords, numberWords, partsFromRows, UNITS, type PartInput, type PartProblems, OneAtATime, partFormLocked } from "./rules";

const BLANK: PartInput = { partNumber: "", name: "", category: "", unit: "each", cost: "", price: "", barcode: "", reorderLevel: "" };

/**
 * Part form (SPEC "Screens": Form): Add part (/m/inventory/new) and Edit part
 * (/m/inventory/part/:id/edit). Number, name, category, unit, cost, price, barcode, reorder
 * level. Checked here first (rules.ts checkPart), then by the database, whose words show in the
 * error box ("Part number SK-220 is already used.", "Barcode 0623... is already used.").
 * Admin and office only; anyone else sees the database's "Only the office can change stock." above
 * the part's values, read only, with Cancel and no Save (click-through E14). Someone whose "See part
 * cost" is Off gets no Cost field, and the save leaves cost out (explore2 #2).
 */
export function PartForm() {
  const { partId } = useParams();
  const load = useCallback(async (): Promise<{ input: PartInput; seesCost: boolean } | null> => {
    const seesCost = await loadSeesCost();
    if (!partId) return { input: BLANK, seesCost };
    const p = partsFromRows(await loadStock(partId))[0];
    if (!p) return null;
    const input: PartInput = {
      partNumber: p.part_number,
      name: p.name,
      category: p.category ?? "",
      unit: p.unit,
      cost: moneyWords(p.cost_cents).replace(/,/g, ""),
      price: moneyWords(p.price_cents).replace(/,/g, ""),
      barcode: p.barcode ?? "",
      reorderLevel: numberWords(p.reorder_level),
    };
    return { input, seesCost };
  }, [partId]);
  const title = partId ? "Edit part" : "Add part";
  const { state, reload } = useLoad(load, "PART-FORM", title, "We couldn't find that part.");
  if (state.status !== "ready") return <NotReady title={title} testId="screen-part-form" state={state} reload={() => void reload()} />;
  return (
    <PartFormView key={partId ?? "new"} partId={partId ?? null} start={state.data.input} seesCost={state.data.seesCost} title={title} />
  );
}

function PartFormView({ partId, start, seesCost, title }: { partId: string | null; start: PartInput; seesCost: boolean; title: string }) {
  const me = useMe();
  const navigate = useNavigate();
  const [v, setV] = useState<PartInput>(start);
  const [problems, setProblems] = useState<PartProblems>({});
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const dirty = JSON.stringify(v) !== JSON.stringify(start);
  useAskBeforeLeaving(dirty && !busy);

  const set = (k: keyof PartInput) => (e: { target: { value: string } }) => setV({ ...v, [k]: e.target.value });

  // One save at a time: a second click in the same instant does nothing (click-through E8).
  const gate = useRef(new OneAtATime());
  const save = async () => {
    if (busy) return;
    setError(null);
    const c = checkPart(v, seesCost);
    setProblems(c.problems);
    if (!c.row) return;
    setBusy(true);
    try {
      const r = partId
        ? await db().from("inventory_items").update(c.row).eq("id", partId).select("id").maybeSingle()
        : await db().from("inventory_items").insert(c.row).select("id").single();
      if (r.error) {
        setError(saveError(r.error, "part", "PART-SAVE", title, me.business));
        return;
      }
      const row = must(r) as { id: string } | null;
      if (!row) {
        setError(makeError("We couldn't save the part. Try again.", "PART-SAVE-NO-ROW", title, me.business));
        return;
      }
      void navigate(paths.part(row.id), { replace: !partId });
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, "PART-SAVE-NETWORK", title, me.business));
    } finally {
      setBusy(false);
    }
  };

  const cancel = () => void navigate(partId ? paths.part(partId) : paths.parts);

  if (partFormLocked(me.canChange)) {
    const unitLabel = UNITS.find((u) => u.value === v.unit)?.label ?? v.unit;
    const facts = partId
      ? [
          { label: "Part number", value: v.partNumber },
          { label: "Name", value: v.name },
          { label: "Category", value: v.category },
          { label: "Unit", value: unitLabel },
          { label: "Price ($)", value: v.price },
          { label: "Barcode", value: v.barcode },
          { label: "Reorder level", value: v.reorderLevel },
        ].filter((f) => f.value)
      : [];
    return (
      <FormPage
        title={title}
        testId="screen-part-form"
        actions={
          <Button variant="neutral" onClick={cancel}>
            Cancel
          </Button>
        }
      >
        <FormMessage>Only the office can change stock.</FormMessage>
        {facts.map((f) => (
          <ReadOnlyField key={f.label} label={f.label} value={f.value} />
        ))}
      </FormPage>
    );
  }

  return (
    <FormPage
      title={title}
      testId="screen-part-form"
      onSubmit={() => void gate.current.run(save)}
      actions={
        <>
          <Button variant="neutral" onClick={cancel} disabled={busy}>
            Cancel
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
            {busy ? "Saving…" : "Save part"}
          </Button>
        </>
      }
    >
      <Field id="part-number" label="Part number" value={v.partNumber} onChange={set("partNumber")} error={problems.partNumber} autoComplete="off" />
      <Field id="part-name" label="Name" value={v.name} onChange={set("name")} error={problems.name} autoComplete="off" />
      <Field id="part-category" label="Category (optional)" value={v.category} onChange={set("category")} autoComplete="off" />
      <SelectField id="part-unit" label="Unit" placeholder="Choose a unit" options={UNITS} value={v.unit} onChange={set("unit")} />
      {seesCost ? (
        <Field id="part-cost" label="Cost ($)" inputMode="decimal" value={v.cost} onChange={set("cost")} error={problems.cost} hint="What the shop pays, per unit." />
      ) : null}
      <Field id="part-price" label="Price ($)" inputMode="decimal" value={v.price} onChange={set("price")} error={problems.price} hint="What the customer pays, per unit." />
      <Field id="part-barcode" label="Barcode (optional)" value={v.barcode} onChange={set("barcode")} autoComplete="off" />
      <Field
        id="part-reorder"
        label="Reorder level"
        inputMode="decimal"
        value={v.reorderLevel}
        onChange={set("reorderLevel")}
        error={problems.reorderLevel}
        hint="Shown as Low when on hand is at or below this."
      />
      {error ? <ErrorBox error={error} /> : null}
    </FormPage>
  );
}
