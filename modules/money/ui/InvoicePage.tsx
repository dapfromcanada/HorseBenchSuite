import { useCallback, useState } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { DetailPage } from "@/components/app/DetailPage";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field } from "@/components/app/FormPage";
import { ListCell, ListTable } from "@/components/app/ListPage";
import { Button } from "@/components/ui/button";
import type { AppError } from "@/lib/errors";
import {
  addressWords,
  dateWords,
  db,
  loadBusiness,
  loadInvoice,
  loadJobSite,
  loadLines,
  must,
  networkError,
  saveError,
  useBusiness,
  useCanBill,
  useIsOffice,
  useLoad,
  type Business,
  type InvoiceView,
  type LineRow,
  type PaymentRow,
  type Site,
} from "./data";
import { InvoiceBadges, LinesTable, Note, NotReady } from "./parts";
import { paths } from "./paths";
import { canVoid, dollars, invoiceTitle, lineIsWorkedOut, METHODS, notFoundWords } from "./rules";

type Data = { invoice: InvoiceView; lines: LineRow[]; payments: PaymentRow[]; business: Business | null; site: Site | null };
type Asking = null | "approve" | "void" | "delete" | { remove: LineRow };

const dash = (v: string | null | undefined) => (v && v.trim() ? v : "—");

/**
 * Invoice (SPEC "Screens": Detail page). Title "Invoice 2326" (a draft: "Draft invoice") with its
 * badge; side panel: the business, the customer and site, the job (linked), issued, due, total,
 * paid, balance. Tabs: Lines (with subtotal, tax, total) and Payments.
 * Buttons for someone with billing (slice 5.1, useCanBill), by status:
 *   draft:    Delete draft (asks), Add line, Approve (asks with the SPEC's words; money_approve
 *             gives the next number). Each line: Change, Remove (asks).
 *   approved: Void (asks for a reason; only with no payment on it, pass 3), Print, Record payment (while something is owed).
 *   void:     Print.
 * Anyone else is told why (refusalWords: "Only the office can see invoices.", or for an office
 * person switched off "You can't work on invoices. Ask an admin to turn it on for you."); the database
 * shows them nothing. Approve is shown only with billing: the only people the database lets approve
 * (a person, never an agent or our side's scripts; agents never use these screens).
 */
export function InvoicePage() {
  const { invoiceId = "" } = useParams();
  const canBill = useCanBill();
  const isOffice = useIsOffice();
  const load = useCallback(async (): Promise<Data | null> => {
    const invoice = await loadInvoice(invoiceId);
    if (!invoice) return null;
    const [lines, payments, business, site] = await Promise.all([
      loadLines(invoice.id),
      db().from("money_payments").select("id, amount_cents, paid_on, method, note").eq("invoice_id", invoice.id).order("paid_on"),
      loadBusiness(),
      loadJobSite(invoice.job_id),
    ]);
    return { invoice, lines, payments: (must(payments) ?? []) as PaymentRow[], business, site };
  }, [invoiceId]);
  const { state, reload } = useLoad(load, "INVOICE-PAGE", "Invoice", notFoundWords(canBill, "We couldn't find that invoice.", isOffice));
  if (state.status !== "ready") return <NotReady title="Invoice" testId="screen-invoice" state={state} reload={() => void reload()} />;
  return <InvoiceViewPage data={state.data} reload={() => void reload()} />;
}

function InvoiceViewPage({ data, reload }: { data: Data; reload: () => void }) {
  const { invoice, lines, payments, business, site } = data;
  const canBill = useCanBill();
  const businessName = useBusiness();
  const navigate = useNavigate();
  const [asking, setAsking] = useState<Asking>(null);
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);

  const title = invoiceTitle(invoice.number);
  const money = (c: number) => dollars(c, invoice.currency);
  const draft = invoice.status === "draft";
  const approved = invoice.status === "approved";
  const customer = invoice.customer_name ?? "";

  const ask = (what: Asking) => {
    setReason("");
    setError(null);
    setAsking(what);
  };

  // One runner for the four asked actions; a refusal stays in the dialog with the database's words.
  const run = async (code: string, call: () => PromiseLike<{ error: { message: string; code?: string } | null }>, after: () => void) => {
    if (busy) return;
    setBusy(true);
    setError(null);
    try {
      const { error: e } = await call();
      if (e) {
        setError(saveError(e, "invoice", code, title, businessName));
        return;
      }
      setAsking(null);
      after();
    } catch {
      setError(networkError(code, title, businessName));
    } finally {
      setBusy(false);
    }
  };

  const approve = () => void run("INVOICE-APPROVE", () => db().rpc("money_approve", { invoice_id: invoice.id }), reload);
  const voidIt = () => void run("INVOICE-VOID", () => db().rpc("money_void", { invoice_id: invoice.id, reason }), reload);
  const remove = (l: LineRow) => void run("INVOICE-LINE-REMOVE", () => db().rpc("money_remove_line", { line_id: l.id }), reload);
  const deleteDraft = () =>
    void run(
      "INVOICE-DELETE",
      () => db().from("money_invoices").delete().eq("id", invoice.id),
      () => void navigate(invoice.job_id ? paths.job(invoice.job_id) : paths.invoices),
    );

  const actions = !canBill ? null : draft ? (
    <>
      <Button variant="neutral" onClick={() => ask("delete")}>
        Delete draft
      </Button>
      {/* Slice 5.6: a deposit or progress invoice is one worked-out line; delete it and make a new one. */}
      {invoice.kind === "job" ? (
        <Button variant="neutral" onClick={() => void navigate(paths.addLine(invoice.id))}>
          Add line
        </Button>
      ) : null}
      <Button variant="main" onClick={() => ask("approve")}>
        Approve
      </Button>
    </>
  ) : approved ? (
    <>
      {canVoid(invoice) ? (
        <Button variant="neutral" onClick={() => ask("void")}>
          Void
        </Button>
      ) : null}
      <Button variant="neutral" onClick={() => void navigate(paths.print(invoice.id))}>
        Print
      </Button>
      {invoice.balance_cents > 0 ? (
        <Button variant="main" onClick={() => void navigate(paths.payment(invoice.id))}>
          Record payment
        </Button>
      ) : null}
    </>
  ) : (
    <Button variant="neutral" onClick={() => void navigate(paths.print(invoice.id))}>
      Print
    </Button>
  );

  const lineActions =
    canBill && draft
      ? (l: LineRow) =>
          invoice.kind !== "job" || lineIsWorkedOut(l.kind) ? null : (
          <span className="flex flex-wrap justify-end gap-2">
            <Button variant="neutral" onClick={() => void navigate(paths.line(invoice.id, l.id))}>
              Change
            </Button>
            <Button variant="neutral" onClick={() => ask({ remove: l })}>
              Remove
            </Button>
          </span>
        )
      : undefined;

  const methodWords = (m: string) => METHODS.find((x) => x.value === m)?.label ?? m;
  const paymentsTab =
    payments.length === 0 ? (
      <Note testId="payments-empty">{approved ? "No payments yet." : draft ? "Approve the invoice before recording a payment." : "No payments."}</Note>
    ) : (
      <ListTable head={["Paid on", "How paid", "Note", "Amount ($)"]}>
        {payments.map((p) => (
          <tr key={p.id} data-testid="invoice-payment">
            <ListCell>{dateWords(p.paid_on)}</ListCell>
            <ListCell>{methodWords(p.method)}</ListCell>
            <ListCell>{p.note ?? ""}</ListCell>
            <ListCell className="text-right tabular-nums">{money(p.amount_cents)}</ListCell>
          </tr>
        ))}
      </ListTable>
    );

  const linesTab = (
    <div className="flex flex-col gap-4">
      {lines.length === 0 ? <Note testId="lines-empty">No lines yet. Add a line.</Note> : null}
      <LinesTable invoice={invoice} lines={lines} actions={lineActions} />
      {invoice.status === "void" ? <Note testId="invoice-void-reason">Void. Reason: {invoice.void_reason}</Note> : null}
    </div>
  );

  return (
    <>
      <DetailPage
        title={title}
        badge={<InvoiceBadges invoice={invoice} testId="invoice-status" />}
        testId="screen-invoice"
        actions={actions}
        facts={[
          {
            label: "From",
            value: business ? (
              <span className="flex flex-col">
                <span>{dash(business.legal_name)}</span>
                <span className="text-text-muted">{addressWords(business)}</span>
                {business.tax_number ? <span className="text-text-muted">Tax number {business.tax_number}</span> : null}
              </span>
            ) : (
              "—"
            ),
          },
          {
            label: "Customer",
            value: (
              <span className="flex flex-col" data-testid="invoice-customer">
                <span>{dash(customer)}</span>
                {site ? <span className="text-text-muted">{[site.name, addressWords(site)].filter(Boolean).join(", ")}</span> : null}
              </span>
            ),
          },
          {
            label: "Job",
            value: invoice.job_id && invoice.job_number ? (
              <Link to={paths.job(invoice.job_id)} className="text-text underline underline-offset-4">
                Job {invoice.job_number}
              </Link>
            ) : (
              "—"
            ),
          },
          { label: "Issued", value: draft ? "Not yet" : dateWords(invoice.issued_on) },
          { label: "Due", value: draft ? "Not yet" : dateWords(invoice.due_on) },
          ...(invoice.note ? [{ label: "Note", value: invoice.note }] : []),
          { label: "Total", value: <span data-testid="invoice-total-fact">{money(invoice.total_cents)}</span> },
          ...(approved
            ? [
                { label: "Paid", value: money(invoice.paid_cents) },
                { label: "Balance", value: <span data-testid="invoice-balance">{money(invoice.balance_cents)}</span> },
              ]
            : []),
        ]}
        tabs={[
          { id: "lines", label: "Lines", content: linesTab },
          { id: "payments", label: "Payments", content: paymentsTab },
        ]}
      />
      {asking === "approve" ? (
        <ConfirmDialog
          title={`Approve invoice for ${customer}, ${money(invoice.total_cents)}?`}
          message={<span>It gets the next number and can't be changed after.</span>}
          confirmLabel="Approve"
          busyLabel="Approving…"
          busy={busy}
          onConfirm={approve}
          onCancel={() => setAsking(null)}
        >
          {error ? <ErrorBox error={error} /> : null}
        </ConfirmDialog>
      ) : null}
      {asking === "void" ? (
        <ConfirmDialog
          title={`Void ${title.toLowerCase()}?`}
          message={
            <div className="flex flex-col gap-4">
              <span>It keeps its number, which is never used again. The job can be invoiced again.</span>
              <Field id="void-reason" label="Reason" required value={reason} onChange={(e) => setReason(e.target.value)} />
            </div>
          }
          confirmLabel="Void"
          cancelLabel="Keep invoice"
          busyLabel="Voiding…"
          busy={busy}
          onConfirm={voidIt}
          onCancel={() => setAsking(null)}
        >
          {error ? <ErrorBox error={error} /> : null}
        </ConfirmDialog>
      ) : null}
      {asking === "delete" ? (
        <ConfirmDialog
          title={`Delete this draft invoice for ${customer}?`}
          message={<span>Its lines go with it.</span>}
          confirmLabel="Delete draft"
          cancelLabel="Keep draft"
          busyLabel="Deleting…"
          busy={busy}
          onConfirm={deleteDraft}
          onCancel={() => setAsking(null)}
        >
          {error ? <ErrorBox error={error} /> : null}
        </ConfirmDialog>
      ) : null}
      {asking && typeof asking === "object" ? (
        <ConfirmDialog
          title={`Remove the line "${asking.remove.description}"?`}
          message={<span>The totals are worked out again.</span>}
          confirmLabel="Remove"
          cancelLabel="Keep line"
          busyLabel="Removing…"
          busy={busy}
          onConfirm={() => remove(asking.remove)}
          onCancel={() => setAsking(null)}
        >
          {error ? <ErrorBox error={error} /> : null}
        </ConfirmDialog>
      ) : null}
    </>
  );
}
