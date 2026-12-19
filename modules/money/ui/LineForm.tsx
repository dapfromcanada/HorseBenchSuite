import { useCallback, useState } from "react";
import { useNavigate, useParams } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import type { AppError } from "@/lib/errors";
import { db, LINE_COLUMNS, loadInvoice, must, networkError, saveError, useAskBeforeLeaving, useBusiness, useCanBill, useIsOffice, useLoad, type InvoiceView, type LineRow } from "./data";
import { BlockedPage, NotReady } from "./parts";
import { paths } from "./paths";
import { centsText, FORM_WORDS, invoiceTitle, KIND_WORDS, lineBlocked, MESSAGES, notFoundWords, parseCents, parseQty, qtyWords } from "./rules";

type Data = { invoice: InvoiceView; line: LineRow | null };
type Values = { kind: string; description: string; part_number: string; qty: string; price: string };
type Errors = Partial<Record<keyof Values, string>>;

/** Each field's check (on leaving it, and again on Save). */
function check(v: Values): Errors {
  const out: Errors = {};
  if (!v.description.trim()) out.description = MESSAGES.describeLine;
  const qty = parseQty(v.qty);
  if (v.qty.trim() === "" || (qty !== null && qty <= 0)) out.qty = MESSAGES.moreThanZero;
  else if (qty === null) out.qty = /^-/.test(v.qty.trim()) ? MESSAGES.moreThanZero : FORM_WORDS.number;
  if (/^-/.test(v.price.trim())) out.price = MESSAGES.priceBelowZero;
  else if (parseCents(v.price) === null) out.price = FORM_WORDS.amount;
  return out;
}

/**
 * Add line / Change line (Form), on a draft only: kind (Part, Other, Labour), what it's for, part
 * number, qty, unit price. The database works out the amount and the invoice's totals
 * (money_add_line, money_change_line) and refuses an approved invoice with its own words. An
 * approved invoice's address shows "An approved invoice can't be changed. Void it and make a new
 * one." and no form (X9); a tech is told "Only the office can see invoices.".
 */
export function LineForm() {
  const { invoiceId = "", lineId } = useParams();
  const load = useCallback(async (): Promise<Data | null> => {
    const invoice = await loadInvoice(invoiceId);
    if (!invoice) return null;
    if (!lineId) return { invoice, line: null };
    const line = must(await db().from("money_invoice_lines").select(LINE_COLUMNS).eq("id", lineId).eq("invoice_id", invoiceId).maybeSingle()) as LineRow | null;
    return line ? { invoice, line } : null;
  }, [invoiceId, lineId]);
  const canBill = useCanBill();
  const isOffice = useIsOffice();
  const title = lineId ? "Change line" : "Add line";
  const { state, reload } = useLoad(load, "INVOICE-LINE", title, notFoundWords(canBill, "We couldn't find that line.", isOffice));
  if (state.status !== "ready") return <NotReady title={title} testId="screen-invoice-line" state={state} reload={() => void reload()} />;
  const why = lineBlocked(state.data.invoice.status);
  if (why) return <BlockedPage title={title} testId="screen-invoice-line" invoiceId={state.data.invoice.id} words={why} />;
  return <LineFormView data={state.data} title={title} />;
}

function LineFormView({ data, title }: { data: Data; title: string }) {
  const { invoice, line } = data;
  const navigate = useNavigate();
  const business = useBusiness();
  const start: Values = {
    kind: line?.kind ?? "part",
    description: line?.description ?? "",
    part_number: line?.part_number ?? "",
    qty: line ? qtyWords(Number(line.qty)) : "",
    price: line ? centsText(line.unit_price_cents) : "",
  };
  const [v, setV] = useState<Values>(start);
  const [errors, setErrors] = useState<Errors>({});
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const dirty = JSON.stringify(v) !== JSON.stringify(start);
  useAskBeforeLeaving(dirty && !busy);

  const set = (k: keyof Values) => (e: { target: { value: string } }) => setV((x) => ({ ...x, [k]: e.target.value }));
  const leave = (k: keyof Values) => () => setErrors((x) => ({ ...x, [k]: check(v)[k] }));
  const back = () => void navigate(paths.invoice(invoice.id));

  const save = async () => {
    if (busy) return;
    const found = check(v);
    setErrors(found);
    if (Object.keys(found).length > 0) {
      setError(null);
      return;
    }
    setBusy(true);
    setError(null);
    const args = {
      kind: v.kind,
      description: v.description.trim(),
      qty: parseQty(v.qty),
      unit_price_cents: parseCents(v.price),
      part_number: v.part_number.trim() || null,
    };
    const code = line ? "INVOICE-LINE-CHANGE" : "INVOICE-LINE-ADD";
    try {
      const { error: e } = line
        ? await db().rpc("money_change_line", { line_id: line.id, ...args })
        : await db().rpc("money_add_line", { invoice_id: invoice.id, ...args });
      if (e) {
        setError(saveError(e, "line", code, title, business));
        return;
      }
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
      testId="screen-invoice-line"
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
      <p className="m-0 text-body text-text-muted">
        {invoiceTitle(invoice.number)}
        {invoice.customer_name ? ` for ${invoice.customer_name}` : ""}
      </p>
      {error ? <ErrorBox error={error} /> : null}
      <SelectField
        id="line-kind"
        label="Kind"
        placeholder="Choose a kind"
        options={Object.entries(KIND_WORDS).map(([value, label]) => ({ value, label }))}
        value={v.kind}
        onChange={set("kind")}
      />
      <Field id="line-description" label="What it's for" required value={v.description} onChange={set("description")} onBlur={leave("description")} error={errors.description} />
      <Field id="line-part-number" label="Part number (optional)" value={v.part_number} onChange={set("part_number")} />
      <Field id="line-qty" label="Qty" required inputMode="decimal" value={v.qty} onChange={set("qty")} onBlur={leave("qty")} error={errors.qty} />
      <Field id="line-price" label="Unit price ($)" required inputMode="decimal" value={v.price} onChange={set("price")} onBlur={leave("price")} error={errors.price} />
    </FormPage>
  );
}
