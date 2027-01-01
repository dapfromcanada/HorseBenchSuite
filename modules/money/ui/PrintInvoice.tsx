import { useCallback } from "react";
import { useNavigate, useParams } from "react-router";
import { PageActions } from "@/components/app/PageActions";
import { Button } from "@/components/ui/button";
import { addressWords, dateWords, loadBusiness, loadInvoice, loadJobSite, loadLines, useCanBill, useIsOffice, useLoad, usePageTitle, type Business, type InvoiceView, type LineRow, type Site } from "./data";
import { FormPage } from "@/components/app/FormPage";
import { InvoiceBadge, LinesTable, Note, NotReady } from "./parts";
import { paths } from "./paths";
import { dollars, notFoundWords, printBlocked, printTitle } from "./rules";

type Data = { invoice: InvoiceView; lines: LineRow[]; business: Business | null; site: Site | null };

/**
 * Print (SPEC "Screens": page for printing). One page per invoice: the business's legal name,
 * address, phone and tax number; the invoice number, issued and due days; the customer and site;
 * the lines and totals; paid and balance. "Print" opens the browser's print (or save as PDF);
 * the buttons don't print. A draft can't be printed (it has no number yet): the page says so
 * (printBlocked, exploratory pass E9) with a way back to the invoice. A tech is told "Only the
 * office can see invoices." (X9).
 */
export function PrintInvoice() {
  const { invoiceId = "" } = useParams();
  const load = useCallback(async (): Promise<Data | Blocked | null> => {
    const invoice = await loadInvoice(invoiceId);
    if (!invoice) return null;
    const why = printBlocked(invoice.status);
    if (why) return { blocked: why, invoiceId: invoice.id };
    const [lines, business, site] = await Promise.all([loadLines(invoice.id), loadBusiness(), loadJobSite(invoice.job_id)]);
    return { invoice, lines, business, site };
  }, [invoiceId]);
  const canBill = useCanBill();
  const isOffice = useIsOffice();
  const { state, reload } = useLoad(load, "INVOICE-PRINT", "Print", notFoundWords(canBill, "We couldn't find that invoice.", isOffice));
  if (state.status !== "ready") return <NotReady title="Print" testId="screen-invoice-print" state={state} reload={() => void reload()} />;
  if ("blocked" in state.data) return <PrintBlocked blocked={state.data} />;
  return <PrintView data={state.data} />;
}

type Blocked = { blocked: string; invoiceId: string };

function PrintBlocked({ blocked }: { blocked: Blocked }) {
  const navigate = useNavigate();
  return (
    <FormPage
      title="Print"
      testId="screen-invoice-print"
      actions={
        <Button variant="neutral" onClick={() => void navigate(paths.invoice(blocked.invoiceId))}>
          Back to invoice
        </Button>
      }
    >
      <Note testId="print-draft">{blocked.blocked}</Note>
    </FormPage>
  );
}

function PrintView({ data }: { data: Data }) {
  const { invoice, lines, business, site } = data;
  const navigate = useNavigate();
  usePageTitle(printTitle(invoice));
  const money = (c: number) => dollars(c, invoice.currency);
  const row = (label: string, value: string, testId?: string) => (
    <div className="flex justify-between gap-4" data-testid={testId}>
      <span className="text-text-muted">{label}</span>
      <span className="tabular-nums text-text">{value}</span>
    </div>
  );
  return (
    <section data-testid="screen-invoice-print" className="mx-auto flex w-full max-w-form flex-col gap-6 rounded-card border border-border bg-surface p-6 print:border-0 print:p-0">
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div className="flex flex-col gap-1 text-body text-text" data-testid="print-business">
          <span className="text-emphasis font-semibold">{business?.legal_name ?? ""}</span>
          {business ? <span>{addressWords(business)}</span> : null}
          {business?.phone ? <span>{business.phone}</span> : null}
          {business?.tax_number ? <span>Tax number {business.tax_number}</span> : null}
        </div>
        <div className="flex flex-col items-end gap-2">
          <h1 className="m-0 text-title font-semibold text-text">{printTitle(invoice)}</h1>
          {invoice.status === "void" ? <InvoiceBadge invoice={invoice} /> : null}
        </div>
      </div>
      <div className="flex flex-wrap justify-between gap-6 text-body">
        <div className="flex flex-col gap-1 text-text" data-testid="print-customer">
          <span className="text-note text-text-muted">Bill to</span>
          <span className="font-medium">{invoice.customer_name ?? ""}</span>
          {site ? <span>{site.name}</span> : null}
          {site && addressWords(site) ? <span>{addressWords(site)}</span> : null}
        </div>
        <div className="flex flex-col gap-1 text-body">
          {row("Issued", dateWords(invoice.issued_on))}
          {row("Due", dateWords(invoice.due_on), "print-due")}
          {invoice.job_number ? row("Job", String(invoice.job_number)) : null}
        </div>
      </div>
      <LinesTable invoice={invoice} lines={lines} forPrint />
      {invoice.status === "approved" ? (
        <div className="ml-auto flex flex-col gap-1 text-body">
          {row("Paid", money(invoice.paid_cents))}
          {row("Balance", money(invoice.balance_cents), "print-balance")}
        </div>
      ) : null}
      <PageActions className="print:hidden">
        <Button variant="neutral" onClick={() => void navigate(paths.invoice(invoice.id))}>
          Back to invoice
        </Button>
        <Button variant="main" onClick={() => window.print()}>
          Print
        </Button>
      </PageActions>
    </section>
  );
}
