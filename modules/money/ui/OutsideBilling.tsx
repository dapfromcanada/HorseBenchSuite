import { useCallback, useEffect, useState } from "react";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import type { AppError } from "@/lib/errors";
import { db, must, networkError, saveError, useBusiness, useCanBill } from "./data";
import { Note } from "./parts";
import { useCanSeeCost } from "./quoteData";
import { centsText, dollars, FORM_WORDS, OUTSIDE_HOW, parseCents, parsePercent, STEP_MESSAGES } from "./rules";

type How = "at_cost" | "markup" | "customer_pays";
type Values = { how: How | ""; markup: string; cost: string };

/**
 * money's piece for jobs' Work order page, on outside work orders only (slice 5.6), for someone
 * with billing:
 *   - "Bill as": At cost, Markup (with its percent; the Money settings default is filled in) or
 *     Customer pays (no line on our invoice). The office picks each time: no hidden default, and a
 *     time-and-materials final invoice waits until every outside work order has its choice;
 *   - "Actual cost ($)", from the vendor's bill, only with `see_cost`. Blank: the vendor's quoted
 *     cost (5.4) is used, shown as a hint.
 * Saved through money_set_outside_billing and money_set_outside_cost, which check every rule.
 */
export function OutsideBilling({ workOrderId, workOrderNumber, kind }: { workOrderId: string; workOrderNumber: number; kind: string }) {
  const canBill = useCanBill();
  const canSeeCost = useCanSeeCost();
  const business = useBusiness();
  const [start, setStart] = useState<Values | null>(null);
  const [v, setV] = useState<Values>({ how: "", markup: "", cost: "" });
  const [vendorCost, setVendorCost] = useState<number | null>(null);
  const [errors, setErrors] = useState<Partial<Record<keyof Values, string>>>({});
  const [error, setError] = useState<AppError | null>(null);
  const [busy, setBusy] = useState(false);
  const [done, setDone] = useState(false);
  const screen = `Work order ${workOrderNumber}`;
  const outside = kind === "outside";

  const load = useCallback(async () => {
    try {
      const [b, c, vc, s] = await Promise.all([
        db().from("money_outside_billing").select("how, markup_percent").eq("work_order_id", workOrderId).maybeSingle(),
        db().from("money_outside_costs").select("actual_cost_cents").eq("work_order_id", workOrderId).maybeSingle(),
        db().from("work_order_vendor_costs").select("cost_cents").eq("work_order_id", workOrderId).maybeSingle(),
        db().from("money_settings").select("default_markup_percent").maybeSingle(),
      ]);
      const row = must(b) as { how: How; markup_percent: number | null } | null;
      const cost = must(c) as { actual_cost_cents: number } | null;
      const fallback = (must(s) as { default_markup_percent: number | null } | null)?.default_markup_percent ?? null;
      const markup = row?.markup_percent ?? fallback;
      const values: Values = {
        how: row?.how ?? "",
        markup: markup === null ? "" : String(Number(markup)),
        cost: centsText(cost?.actual_cost_cents),
      };
      setVendorCost((must(vc) as { cost_cents: number } | null)?.cost_cents ?? null);
      setStart(values);
      setV(values);
      setError(null);
    } catch {
      setError(networkError("OUTSIDE-BILLING-LOAD", screen, business));
    }
  }, [workOrderId, screen, business]);
  useEffect(() => {
    if (canBill && outside) void load();
  }, [canBill, outside, load]);

  if (!canBill || !outside) return null;
  if (!start) return error ? <ErrorBox error={error} /> : null;

  const check = (x: Values) => {
    const out: Partial<Record<keyof Values, string>> = {};
    if (!x.how) out.how = STEP_MESSAGES.pickHow;
    if (x.how === "markup") {
      if (/^-/.test(x.markup.trim())) out.markup = STEP_MESSAGES.markupBelowZero;
      else if (!x.markup.trim()) out.markup = STEP_MESSAGES.markupPercent;
      else if (parsePercent(x.markup) === null) out.markup = FORM_WORDS.rate;
    }
    if (canSeeCost && x.cost.trim()) {
      if (/^-/.test(x.cost.trim())) out.cost = STEP_MESSAGES.costBelowZero;
      else if (parseCents(x.cost) === null) out.cost = FORM_WORDS.amount;
    }
    return out;
  };

  const save = async () => {
    if (busy) return;
    const found = check(v);
    setErrors(found);
    setDone(false);
    if (Object.keys(found).length > 0) return;
    setBusy(true);
    setError(null);
    try {
      const b = await db().rpc("money_set_outside_billing", {
        work_order_id: workOrderId,
        how: v.how,
        markup_percent: v.how === "markup" ? parsePercent(v.markup) : null,
      });
      if (b.error) {
        setError(saveError(b.error, "billing", "OUTSIDE-BILLING-SAVE", screen, business));
        return;
      }
      if (canSeeCost && v.cost.trim() !== start.cost.trim()) {
        const c = await db().rpc("money_set_outside_cost", {
          work_order_id: workOrderId,
          actual_cost_cents: v.cost.trim() ? parseCents(v.cost) : null,
        });
        if (c.error) {
          setError(saveError(c.error, "cost", "OUTSIDE-COST-SAVE", screen, business));
          return;
        }
      }
      setStart(v);
      setDone(true);
    } catch {
      setError(networkError("OUTSIDE-BILLING-SAVE", screen, business));
    } finally {
      setBusy(false);
    }
  };

  const set = (k: keyof Values) => (e: { target: { value: string } }) => {
    setDone(false);
    setV((x) => ({ ...x, [k]: e.target.value }));
  };

  return (
    <div className="flex flex-col gap-4" data-testid="outside-billing">
      {error ? <ErrorBox error={error} /> : null}
      {done ? <Note testId="outside-billing-saved">Saved.</Note> : null}
      <SelectField
        id="outside-how"
        label="Bill as"
        placeholder="Choose how to bill it"
        options={OUTSIDE_HOW}
        value={v.how}
        onChange={set("how")}
        error={errors.how}
      />
      {v.how === "markup" ? (
        <Field id="outside-markup" label="Markup (%)" required inputMode="decimal" value={v.markup} onChange={set("markup")} error={errors.markup} />
      ) : null}
      {canSeeCost ? (
        <Field
          id="outside-cost"
          label="Actual cost ($)"
          inputMode="decimal"
          value={v.cost}
          onChange={set("cost")}
          error={errors.cost}
          hint={vendorCost !== null ? `Blank uses the vendor's quoted cost, ${dollars(vendorCost)}.` : "From the vendor's bill."}
        />
      ) : null}
      <div>
        <Button variant="neutral" disabled={busy} onClick={() => void save()} data-testid="outside-billing-save">
          {busy ? "Saving…" : "Save billing"}
        </Button>
      </div>
    </div>
  );
}
