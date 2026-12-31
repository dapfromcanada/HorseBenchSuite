import { useCallback } from "react";
import { useNavigate, useParams } from "react-router";
import { FormPage } from "@/components/app/FormPage";
import { ListCell, ListTable } from "@/components/app/ListPage";
import { PageActions } from "@/components/app/PageActions";
import { Button } from "@/components/ui/button";
import { addressWords, dateWords, loadBusiness, loadTaxName, useLoad, usePageTitle, type Business } from "./data";
import { Note, NotReady } from "./parts";
import { paths, type ParentRef } from "./paths";
import { loadChangeOrder, loadNames, loadParts, loadQuote, useCanQuote, type ChangeOrderView, type QuoteLineRow, type QuoteView } from "./quoteData";
import { STYLE_WORDS } from "./quoteRules";
import { dollars, printQuoteTotal, qtyWords, QUOTE_MESSAGES, quotePrintTitle, quoteTotalWords } from "./rules";

type Data = { ref: ParentRef; quote: QuoteView | null; co: ChangeOrderView | null; lines: QuoteLineRow[]; business: Business | null; taxName: string | null; names: Record<string, string> };

/**
 * Print a quote or change order (slice 5.5, page for printing): the business's name and address,
 * Q-n or CO-n, the customer and site, the lines and total (time and materials: the hourly rate and
 * the rough estimate), that tax comes on the invoice, good until. "Print" opens the browser's print
 * (or save as PDF). Expected work orders are the shop's own plan and are not printed.
 */
export function PrintQuote({ kind }: { kind: "quote" | "change_order" }) {
  const { quoteId = "", changeOrderId = "" } = useParams();
  const id = kind === "quote" ? quoteId : changeOrderId;
  const canQuote = useCanQuote();
  const load = useCallback(async (): Promise<Data | null> => {
    const ref: ParentRef = { kind, id };
    const [quote, co] = kind === "quote" ? [await loadQuote(id), null] : [null, await loadChangeOrder(id)];
    if (!quote && !co) return null;
    const [parts, business, taxName, names] = await Promise.all([loadParts(ref), loadBusiness(), loadTaxName(), loadNames()]);
    return { ref, quote, co, lines: parts.lines, business, taxName, names };
  }, [kind, id]);
  const { state, reload } = useLoad(load, "QUOTE-PRINT", "Print", "We couldn't find that quote.");
  if (!canQuote) {
    return (
      <FormPage title="Print" testId="screen-quote-print">
        <Note>{QUOTE_MESSAGES.noQuotes}</Note>
      </FormPage>
    );
  }
  if (state.status !== "ready") return <NotReady title="Print" testId="screen-quote-print" state={state} reload={() => void reload()} />;
  return <PrintView data={state.data} />;
}

function PrintView({ data }: { data: Data }) {
  const { ref, quote, co, lines, business, taxName, names } = data;
  const navigate = useNavigate();
  const row = (quote ?? co) as QuoteView | ChangeOrderView;
  const heading = quotePrintTitle(ref.kind, row.label);
  usePageTitle(heading);
  const total = printQuoteTotal(business?.tax_registered ?? null, taxName);
  const money = (c: number) => dollars(c, row.currency);
  const fact = (label: string, value: string, testId?: string) => (
    <div className="flex justify-between gap-4" data-testid={testId}>
      <span className="text-text-muted">{label}</span>
      <span className="tabular-nums text-text">{value}</span>
    </div>
  );
  const right = "text-right tabular-nums";
  return (
    <section data-testid="screen-quote-print" className="mx-auto flex w-full max-w-form flex-col gap-6 rounded-card border border-border bg-surface p-6 print:border-0 print:p-0">
      <div className="flex flex-wrap items-start justify-between gap-4">
        <div className="flex flex-col gap-1 text-body text-text">
          <span className="text-emphasis font-semibold">{business?.legal_name ?? ""}</span>
          {business ? <span>{addressWords(business)}</span> : null}
          {business?.phone ? <span>{business.phone}</span> : null}
        </div>
        <div className="flex flex-col items-end gap-1">
          <h1 className="m-0 text-title font-semibold text-text">{heading}</h1>
          <span className="text-body text-text wrap-anywhere">{row.title}</span>
        </div>
      </div>
      <div className="flex flex-wrap justify-between gap-6 text-body">
        {quote ? (
          <div className="flex flex-col gap-1 text-text" data-testid="print-quote-customer">
            <span className="text-note text-text-muted">For</span>
            <span className="font-medium">{quote.customer_name ?? ""}</span>
            {quote.site_id ? <span>{names[quote.site_id] ?? ""}</span> : null}
            {quote.equipment_id ? <span>{names[quote.equipment_id] ?? ""}</span> : null}
          </div>
        ) : (
          <div className="flex flex-col gap-1 text-text">{co?.reason ? <span>{co.reason}</span> : null}</div>
        )}
        <div className="flex flex-col gap-1 text-body">{fact("Date", dateWords(row.created_at.slice(0, 10)))}</div>
      </div>
      {quote?.style === "time_and_materials" ? (
        <div className="flex flex-col gap-1 text-body">
          {fact("Style", STYLE_WORDS.time_and_materials)}
          {quote.hourly_rate_cents != null ? fact("Hourly rate", `${money(quote.hourly_rate_cents)} an hour`) : null}
          {quote.estimate_cents != null ? fact("Rough estimate", money(quote.estimate_cents)) : null}
        </div>
      ) : null}
      {lines.length ? (
        <ListTable head={["Line", "Qty", "Unit price ($)", "Amount ($)"]}>
          {lines.map((l) => (
            <tr key={l.id}>
              <ListCell>{l.description}</ListCell>
              <ListCell className={right}>{qtyWords(Number(l.qty))}</ListCell>
              <ListCell className={right}>{money(l.unit_price_cents)}</ListCell>
              <ListCell className={right}>{money(l.amount_cents)}</ListCell>
            </tr>
          ))}
        </ListTable>
      ) : null}
      <div className="ml-auto flex flex-col gap-1 text-body text-text">
        {fact(total.label, quote ? quoteTotalWords(quote) : money(row.total_cents), "print-quote-total")}
        {total.tax ? <span data-testid="print-quote-tax">{total.tax}</span> : null}
        {row.good_until ? <span data-testid="print-quote-good-until">Good until {dateWords(row.good_until)}</span> : null}
      </div>
      <PageActions className="print:hidden">
        <Button variant="neutral" onClick={() => void navigate(paths.parent(ref))}>
          {ref.kind === "quote" ? "Back to quote" : "Back to change order"}
        </Button>
        <Button variant="main" onClick={() => window.print()}>
          Print
        </Button>
      </PageActions>
    </section>
  );
}
