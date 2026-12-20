import { useCallback, useState } from "react";
import { useNavigate, useParams } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import type { AppError } from "@/lib/errors";
import { loadInvoice, networkError, saveError, shopToday, db, useAskBeforeLeaving, useBusiness, useCanBill, useIsOffice, useLoad, type InvoiceView } from "./data";
import { BlockedPage, NotReady } from "./parts";
import { paths } from "./paths";
import { centsText, dollars, FORM_WORDS, invoiceTitle, MESSAGES, METHODS, notFoundWords, parseCents, paymentBlocked } from "./rules";

type Data = { invoice: InvoiceView; today: string };
type Values = { amount: string; paid_on: string; method: string; note: string };
type Errors = Partial<Record<keyof Values, string>>;

function check(v: Values): Errors {
  const out: Errors = {};
  const cents = parseCents(v.amount);
  if (/^-/.test(v.amount.trim()) || cents === 0) out.amount = MESSAGES.moreThanZero;
  else if (cents === null) out.amount = FORM_WORDS.amount;
  if (!/^\d{4}-\d{2}-\d{2}$/.test(v.paid_on)) out.paid_on = FORM_WORDS.date;
  if (!v.method) out.method = FORM_WORDS.method;
  return out;
}

/**
 * Record payment (Form), on an approved invoice: amount (filled in with what's owing, so the
 * person sees it), the day it was paid (the shop's today, shown), how it was paid, a note. The
 * database refuses more than the balance with its own words (money_record_payment). A draft's
 * address shows "Approve the invoice before recording a payment." and no form (X9); a tech is
 * told "Only the office can see invoices.".
 */
export function PaymentForm() {
  const { invoiceId = "" } = useParams();
  const canBill = useCanBill();
  const isOffice = useIsOffice();
  const load = useCallback(async (): Promise<Data | null> => {
    const [invoice, today] = await Promise.all([loadInvoice(invoiceId), shopToday()]);
    return invoice ? { invoice, today } : null;
  }, [invoiceId]);
  const { state, reload } = useLoad(load, "INVOICE-PAYMENT", "Record payment", notFoundWords(canBill, "We couldn't find that invoice.", isOffice));
  if (state.status !== "ready") return <NotReady title="Record payment" testId="screen-invoice-payment" state={state} reload={() => void reload()} />;
  const why = paymentBlocked(state.data.invoice.status);
  if (why) return <BlockedPage title="Record payment" testId="screen-invoice-payment" invoiceId={state.data.invoice.id} words={why} />;
  return <PaymentFormView data={state.data} />;
}

function PaymentFormView({ data }: { data: Data }) {
  const { invoice, today } = data;
  const navigate = useNavigate();
  const business = useBusiness();
  const title = "Record payment";
  const start: Values = { amount: centsText(invoice.balance_cents), paid_on: today, method: "", note: "" };
  const [v, setV] = useState<Values>(start);
  const [errors, setErrors] = useState<Errors>({});
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  useAskBeforeLeaving(JSON.stringify(v) !== JSON.stringify(start) && !busy);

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
    try {
      const { error: e } = await db().rpc("money_record_payment", {
        invoice_id: invoice.id,
        amount_cents: parseCents(v.amount),
        paid_on: v.paid_on,
        method: v.method,
        note: v.note.trim() || null,
      });
      if (e) {
        setError(saveError(e, "payment", "INVOICE-PAYMENT", title, business));
        return;
      }
      back();
    } catch {
      setError(networkError("INVOICE-PAYMENT", title, business));
    } finally {
      setBusy(false);
    }
  };

  return (
    <FormPage
      title={title}
      testId="screen-invoice-payment"
      onSubmit={() => void save()}
      actions={
        <>
          <Button variant="neutral" onClick={back}>
            Cancel
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
            {busy ? "Saving…" : "Save payment"}
          </Button>
        </>
      }
    >
      <p className="m-0 text-body text-text-muted" data-testid="payment-owing">
        {invoiceTitle(invoice.number)}
        {invoice.customer_name ? ` for ${invoice.customer_name}` : ""}: {dollars(invoice.balance_cents, invoice.currency)} owing
      </p>
      {error ? <ErrorBox error={error} /> : null}
      <Field id="payment-amount" label="Amount ($)" required inputMode="decimal" value={v.amount} onChange={set("amount")} onBlur={leave("amount")} error={errors.amount} />
      <Field id="payment-paid-on" label="Paid on" required type="date" value={v.paid_on} onChange={set("paid_on")} onBlur={leave("paid_on")} error={errors.paid_on} />
      <SelectField
        id="payment-method"
        label="How paid"
        placeholder="Choose how it was paid"
        options={METHODS}
        value={v.method}
        onChange={set("method")}
        error={errors.method}
      />
      <Field id="payment-note" label="Note (optional)" value={v.note} onChange={set("note")} />
    </FormPage>
  );
}
