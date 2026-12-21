import { useCallback, useState } from "react";
import { useNavigate, useParams } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import type { AppError } from "@/lib/errors";
import { db, must, networkError, saveError, useAskBeforeLeaving, useBusiness, useLoad } from "./data";
import { Note, NotReady } from "./parts";
import { paths, type ParentRef } from "./paths";
import {
  loadChangeOrder,
  loadParts,
  loadQuote,
  loadVendors,
  parentColumn,
  PLANNED_COLUMNS,
  QUOTE_LINE_COLUMNS,
  useCanQuote,
  type Pick,
  type PlannedRow,
  type QuoteLineRow,
} from "./quoteData";
import { PLANNED_KINDS, QUOTE_LINE_KINDS } from "./quoteRules";
import { centsText, FORM_WORDS, MESSAGES, parseCents, parseQty, QUOTE_MESSAGES, qtyWords } from "./rules";

type Data = { ref: ParentRef; label: string; status: string; vendors: Pick[]; planned: PlannedRow[]; line: QuoteLineRow | null; wo: PlannedRow | null };

/** Loads the parent, its vendors pick list and the row being changed (if any). */
function useParent(what: "line" | "work_order") {
  const { quoteId, changeOrderId, lineId, plannedId } = useParams();
  const kind = quoteId ? "quote" : "change_order";
  const id = quoteId ?? changeOrderId ?? "";
  const rowId = what === "line" ? lineId : plannedId;
  const load = useCallback(async (): Promise<Data | null> => {
    const ref: ParentRef = { kind, id };
    const parent = kind === "quote" ? await loadQuote(id) : await loadChangeOrder(id);
    if (!parent) return null;
    const [vendors, parts] = await Promise.all([loadVendors(), loadParts(ref)]);
    let line: QuoteLineRow | null = null;
    let wo: PlannedRow | null = null;
    if (rowId && what === "line") {
      line = must(await db().from("money_quote_lines").select(QUOTE_LINE_COLUMNS).eq("id", rowId).eq(parentColumn(ref), id).maybeSingle()) as QuoteLineRow | null;
      if (!line) return null;
    }
    if (rowId && what === "work_order") {
      wo = must(await db().from("money_planned_work_orders").select(PLANNED_COLUMNS).eq("id", rowId).eq(parentColumn(ref), id).maybeSingle()) as PlannedRow | null;
      if (!wo) return null;
    }
    return { ref, label: parent.label, status: parent.status, vendors, planned: parts.planned, line, wo };
  }, [kind, id, rowId, what]);
  return { load, editing: Boolean(rowId) };
}

/** Only a draft is changed; a tech or anyone without `quotes` is told so. */
function Gate({ title, testId, data, children }: { title: string; testId: string; data: Data; children: React.ReactNode }) {
  if (data.status !== "draft") {
    return (
      <FormPage title={title} testId={testId}>
        <Note testId="quote-blocked">{data.ref.kind === "quote" ? QUOTE_MESSAGES.locked : QUOTE_MESSAGES.coLocked}</Note>
      </FormPage>
    );
  }
  return <>{children}</>;
}

type LineValues = { kind: string; description: string; qty: string; price: string; vendor_id: string; planned_work_order_id: string };
type LineErrors = Partial<Record<keyof LineValues, string>>;

function checkLine(v: LineValues): LineErrors {
  const out: LineErrors = {};
  if (!v.description.trim()) out.description = MESSAGES.describeLine;
  const qty = parseQty(v.qty);
  if (v.qty.trim() === "" || (qty !== null && qty <= 0) || /^-/.test(v.qty.trim())) out.qty = MESSAGES.moreThanZero;
  else if (qty === null) out.qty = FORM_WORDS.number;
  if (/^-/.test(v.price.trim())) out.price = MESSAGES.priceBelowZero;
  else if (parseCents(v.price) === null) out.price = FORM_WORDS.amount;
  return out;
}

/**
 * Add line / Change line on a draft quote or change order (slice 5.5, Form): kind (labour,
 * material, outside work, permit, other), what it's for, qty, unit price, vendor (optional) and
 * the expected work order it belongs to (optional). The database works out the amount and the
 * total, and refuses an approved one with its own words.
 */
export function QuoteLineForm() {
  const canQuote = useCanQuote();
  const { load, editing } = useParent("line");
  const title = editing ? "Change line" : "Add line";
  const { state, reload } = useLoad(load, "QUOTE-LINE", title, "We couldn't find that line.");
  if (!canQuote) {
    return (
      <FormPage title={title} testId="screen-quote-line">
        <Note>{QUOTE_MESSAGES.noQuotes}</Note>
      </FormPage>
    );
  }
  if (state.status !== "ready") return <NotReady title={title} testId="screen-quote-line" state={state} reload={() => void reload()} />;
  return (
    <Gate title={title} testId="screen-quote-line" data={state.data}>
      <LineView data={state.data} title={title} />
    </Gate>
  );
}

function LineView({ data, title }: { data: Data; title: string }) {
  const { ref, line } = data;
  const navigate = useNavigate();
  const business = useBusiness();
  const start: LineValues = {
    kind: line?.kind ?? "labour",
    description: line?.description ?? "",
    qty: line ? qtyWords(Number(line.qty)) : "",
    price: line ? centsText(line.unit_price_cents) : "",
    vendor_id: line?.vendor_id ?? "",
    planned_work_order_id: line?.planned_work_order_id ?? "",
  };
  const [v, setV] = useState(start);
  const [errors, setErrors] = useState<LineErrors>({});
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  useAskBeforeLeaving(JSON.stringify(v) !== JSON.stringify(start) && !busy);
  const set = (k: keyof LineValues) => (e: { target: { value: string } }) => setV((x) => ({ ...x, [k]: e.target.value }));
  const leave = (k: keyof LineValues) => () => setErrors((x) => ({ ...x, [k]: checkLine(v)[k] }));
  const back = () => void navigate(paths.parent(ref));

  const save = async () => {
    if (busy) return;
    const found = checkLine(v);
    setErrors(found);
    if (Object.keys(found).length) return setError(null);
    setBusy(true);
    setError(null);
    const row = {
      kind: v.kind,
      description: v.description.trim(),
      qty: parseQty(v.qty),
      unit_price_cents: parseCents(v.price),
      vendor_id: v.vendor_id || null,
      planned_work_order_id: v.planned_work_order_id || null,
    };
    const code = line ? "QUOTE-LINE-CHANGE" : "QUOTE-LINE-ADD";
    try {
      const { error: e } = line
        ? await db().from("money_quote_lines").update(row).eq("id", line.id)
        : await db().from("money_quote_lines").insert({ [parentColumn(ref)]: ref.id, position: 1000, ...row });
      if (e) return setError(saveError(e, "line", code, title, business));
      back();
    } catch {
      setError(networkError(code, title, business));
    } finally {
      setBusy(false);
    }
  };

  const opts = (xs: { id: string; name?: string; title?: string }[]) => xs.map((x) => ({ value: x.id, label: x.name ?? x.title ?? "" }));
  return (
    <FormPage
      title={title}
      testId="screen-quote-line"
      onSubmit={() => void save()}
      actions={
        <>
          <Button variant="neutral" onClick={back}>
            Cancel
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
            {busy ? "Saving…" : "Save line"}
          </Button>
        </>
      }
    >
      <p className="m-0 text-body text-text-muted">{data.label}</p>
      {error ? <ErrorBox error={error} /> : null}
      <SelectField id="qline-kind" label="Kind" placeholder="Choose a kind" options={Object.entries(QUOTE_LINE_KINDS).map(([value, label]) => ({ value, label }))} value={v.kind} onChange={set("kind")} />
      <Field id="qline-description" label="What it's for" required value={v.description} onChange={set("description")} onBlur={leave("description")} error={errors.description} />
      <Field id="qline-qty" label="Qty" required inputMode="decimal" value={v.qty} onChange={set("qty")} onBlur={leave("qty")} error={errors.qty} />
      <Field id="qline-price" label="Unit price ($)" required inputMode="decimal" value={v.price} onChange={set("price")} onBlur={leave("price")} error={errors.price} />
      <SelectField id="qline-vendor" label="Vendor (optional)" placeholder="No vendor" options={opts(data.vendors)} value={v.vendor_id} onChange={set("vendor_id")} />
      {data.planned.length ? (
        <SelectField id="qline-work-order" label="Expected work order (optional)" placeholder="None" options={opts(data.planned)} value={v.planned_work_order_id} onChange={set("planned_work_order_id")} />
      ) : null}
    </FormPage>
  );
}

type WoValues = { title: string; kind: string; vendor_id: string };

/**
 * Add / Change an expected work order on a draft quote or change order (slice 5.5, Form): title,
 * kind (ours, outside, client), vendor (optional). Making the job (or accepting the change order)
 * turns each into a real work order on the job. Hidden when work orders are off.
 */
export function PlannedWorkOrderForm() {
  const canQuote = useCanQuote();
  const { load, editing } = useParent("work_order");
  const title = editing ? "Change expected work order" : "Add expected work order";
  const { state, reload } = useLoad(load, "QUOTE-WORK-ORDER", title, "We couldn't find that work order.");
  if (!canQuote) {
    return (
      <FormPage title={title} testId="screen-quote-work-order">
        <Note>{QUOTE_MESSAGES.noQuotes}</Note>
      </FormPage>
    );
  }
  if (state.status !== "ready") return <NotReady title={title} testId="screen-quote-work-order" state={state} reload={() => void reload()} />;
  return (
    <Gate title={title} testId="screen-quote-work-order" data={state.data}>
      <WoView data={state.data} title={title} />
    </Gate>
  );
}

function WoView({ data, title }: { data: Data; title: string }) {
  const { ref, wo } = data;
  const navigate = useNavigate();
  const business = useBusiness();
  const start: WoValues = { title: wo?.title ?? "", kind: wo?.kind ?? "ours", vendor_id: wo?.vendor_id ?? "" };
  const [v, setV] = useState(start);
  const [titleError, setTitleError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  useAskBeforeLeaving(JSON.stringify(v) !== JSON.stringify(start) && !busy);
  const set = (k: keyof WoValues) => (e: { target: { value: string } }) => setV((x) => ({ ...x, [k]: e.target.value }));
  const back = () => void navigate(paths.parent(ref));

  const save = async () => {
    if (busy) return;
    if (!v.title.trim()) return setTitleError(QUOTE_MESSAGES.woTitle);
    setTitleError(null);
    setBusy(true);
    setError(null);
    const row = { title: v.title.trim(), kind: v.kind, vendor_id: v.vendor_id || null };
    const code = wo ? "QUOTE-WORK-ORDER-CHANGE" : "QUOTE-WORK-ORDER-ADD";
    try {
      const { error: e } = wo
        ? await db().from("money_planned_work_orders").update(row).eq("id", wo.id)
        : await db().from("money_planned_work_orders").insert({ [parentColumn(ref)]: ref.id, position: data.planned.length + 1, ...row });
      if (e) return setError(saveError(e, "work order", code, title, business));
      back();
    } catch {
      setError(networkError(code, title, business));
    } finally {
      setBusy(false);
    }
  };

  return (
    <FormPage
      title={title}
      testId="screen-quote-work-order"
      onSubmit={() => void save()}
      actions={
        <>
          <Button variant="neutral" onClick={back}>
            Cancel
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
            {busy ? "Saving…" : "Save work order"}
          </Button>
        </>
      }
    >
      <p className="m-0 text-body text-text-muted">{data.label}</p>
      {error ? <ErrorBox error={error} /> : null}
      <Field id="qwo-title" label="Title" required value={v.title} onChange={set("title")} error={titleError} />
      <SelectField id="qwo-kind" label="Kind" placeholder="Choose a kind" options={Object.entries(PLANNED_KINDS).map(([value, label]) => ({ value, label }))} value={v.kind} onChange={set("kind")} />
      <SelectField id="qwo-vendor" label="Vendor (optional)" placeholder="No vendor" options={data.vendors.map((x) => ({ value: x.id, label: x.name }))} value={v.vendor_id} onChange={set("vendor_id")} />
    </FormPage>
  );
}
