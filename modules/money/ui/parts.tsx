import type { ReactNode } from "react";
import { useNavigate } from "react-router";
import { ErrorBox } from "@/components/app/ErrorBox";
import { FormMessage, FormPage } from "@/components/app/FormPage";
import { useFrame } from "@/components/app/AppFrame";
import { ListCard, ListCards, ListCell, ListTable } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import type { InvoiceView, LineRow, Loaded } from "./data";
import { paths } from "./paths";
import { dollars, invoiceKindBadge, KIND_WORDS, qtyWords, shownStatus, STATUS_BADGE } from "./rules";

/** A quiet line of text: empty states, "Loading…", "None". */
export function Note({ children, testId }: { children: ReactNode; testId?: string }) {
  return (
    <p data-testid={testId} className="m-0 text-body text-text-muted">
      {children}
    </p>
  );
}

/** A page whose data isn't ready: "Loading…", or the error box with "Try again". */
export function NotReady<T>({ title, testId, state, reload }: { title: string; testId: string; state: Loaded<T>; reload: () => void }) {
  if (state.status === "failed") {
    return (
      <FormPage title={title} testId={testId} actions={<Button onClick={reload}>Try again</Button>}>
        <ErrorBox error={state.error} />
      </FormPage>
    );
  }
  return (
    <FormPage title={title} testId={testId}>
      <FormMessage>Loading…</FormMessage>
    </FormPage>
  );
}

/**
 * A page that can't be used for this invoice (a draft's Print or Record payment, an approved
 * invoice's Add line or Change line): says why, with a way back to the invoice, and no form.
 */
export function BlockedPage({ title, testId, invoiceId, words }: { title: string; testId: string; invoiceId: string; words: string }) {
  const navigate = useNavigate();
  return (
    <FormPage
      title={title}
      testId={testId}
      actions={
        <Button variant="neutral" onClick={() => void navigate(paths.invoice(invoiceId))}>
          Back to invoice
        </Button>
      }
    >
      <Note testId="invoice-blocked">{words}</Note>
    </FormPage>
  );
}

/**
 * Slice 5.6: the status badge, with the kind badge before it on a deposit, progress or final
 * invoice. An invoice from a job with no quote shows only the status badge, exactly as before.
 */
export function InvoiceBadges({ invoice, testId }: { invoice: Pick<InvoiceView, "status" | "paid" | "overdue"> & Partial<Pick<InvoiceView, "kind" | "sequence" | "is_final">>; testId?: string }) {
  if (!invoiceKindBadge(invoice)) return <InvoiceBadge invoice={invoice} testId={testId} />;
  return (
    <span className="inline-flex flex-wrap items-center gap-2">
      <KindBadge invoice={invoice} testId={testId ? `${testId}-kind` : undefined} />
      <InvoiceBadge invoice={invoice} testId={testId} />
    </span>
  );
}

/** An invoice's badge: Draft, Approved, Paid, Overdue or Void. */
export function InvoiceBadge({ invoice, testId }: { invoice: Pick<InvoiceView, "status" | "paid" | "overdue">; testId?: string }) {
  const b = STATUS_BADGE[shownStatus(invoice)];
  return <StatusBadge tone={b.tone} label={b.label} testId={testId} />;
}

/** Slice 5.6: Deposit, Progress 1 or Final; nothing for an invoice from a job with no quote. */
export function KindBadge({ invoice, testId }: { invoice: Partial<Pick<InvoiceView, "kind" | "sequence" | "is_final">>; testId?: string }) {
  const label = invoiceKindBadge(invoice);
  return label ? <StatusBadge tone="neutral" label={label} testId={testId} /> : null;
}

/** "HST 13%" (a whole rate shows no decimals). */
export function taxWords(i: Pick<InvoiceView, "tax_name" | "tax_rate_percent">): string {
  const rate = Number(i.tax_rate_percent);
  return `${i.tax_name || "Tax"} ${Number.isInteger(rate) ? rate : rate.toFixed(2).replace(/0$/, "")}%`;
}

/**
 * The lines and the totals under them (Invoice page, Print page): description, qty, unit price,
 * amount (numbers right-aligned, units in the header); then subtotal, tax and total.
 * `actions` gives each line's buttons (drafts only).
 */
export function LinesTable({
  invoice,
  lines,
  actions,
  forPrint = false,
}: {
  invoice: InvoiceView;
  lines: LineRow[];
  actions?: (l: LineRow) => ReactNode;
  /** The Print page: always the table, whatever the device. */
  forPrint?: boolean;
}) {
  const { layout } = useFrame();
  const money = (c: number) => dollars(c, invoice.currency);
  const right = "text-right tabular-nums";
  if (layout === "touch" && !forPrint) {
    const sum = (label: string, value: string, testId: string) => (
      <div data-testid={testId} className="flex justify-between gap-4 text-body text-text">
        <span className="font-medium">{label}</span>
        <span className="tabular-nums font-medium">{value}</span>
      </div>
    );
    return (
      <div className="flex flex-col gap-4">
        <ListCards>
          {lines.map((l) => (
            <ListCard
              key={l.id}
              testId="invoice-line"
              title={l.description}
              badge={<span className="tabular-nums text-body text-text">{money(l.amount_cents)}</span>}
              facts={[KIND_WORDS[l.kind] ?? l.kind, l.part_number ?? "", `${qtyWords(Number(l.qty))} × ${money(l.unit_price_cents)}`]
                .filter(Boolean)
                .join(" · ")}
              actions={actions ? actions(l) : undefined}
            />
          ))}
        </ListCards>
        {sum("Subtotal", money(invoice.subtotal_cents), "invoice-subtotal")}
        {sum(taxWords(invoice), money(invoice.tax_cents), "invoice-tax")}
        {sum("Total", money(invoice.total_cents), "invoice-total")}
      </div>
    );
  }
  const total = (label: string, value: string, testId: string) => (
    <tr data-testid={testId}>
      <ListCell className="font-medium">{label}</ListCell>
      <ListCell />
      <ListCell />
      <ListCell />
      <ListCell className={`${right} font-medium`}>{value}</ListCell>
      {actions ? <ListCell /> : null}
    </tr>
  );
  return (
    <ListTable head={["Line", "Part number", "Qty", "Unit price ($)", "Amount ($)", ...(actions ? [""] : [])]}>
      {lines.map((l) => (
        <tr key={l.id} data-testid="invoice-line">
          <ListCell>
            {l.description}
            <span className="block text-note text-text-muted">{KIND_WORDS[l.kind] ?? l.kind}</span>
          </ListCell>
          <ListCell>{l.part_number ?? ""}</ListCell>
          <ListCell className={right}>{qtyWords(Number(l.qty))}</ListCell>
          <ListCell className={right}>{money(l.unit_price_cents)}</ListCell>
          <ListCell className={right}>{money(l.amount_cents)}</ListCell>
          {actions ? <ListCell>{actions(l)}</ListCell> : null}
        </tr>
      ))}
      {total("Subtotal", money(invoice.subtotal_cents), "invoice-subtotal")}
      {total(taxWords(invoice), money(invoice.tax_cents), "invoice-tax")}
      {total("Total", money(invoice.total_cents), "invoice-total")}
    </ListTable>
  );
}

/**
 * Slice 5.5: a quote's or change order's warning (good until has passed), in the warning colour,
 * each line starting "Warning:". Warns, never blocks. Nothing when there are none.
 */
export function WarningBox({ warnings, testId }: { warnings: string[]; testId?: string }) {
  if (!warnings.length) return null;
  return (
    <div role="status" data-testid={testId} className="flex flex-col gap-1 rounded-control bg-warning-bg p-4 text-body text-warning-text">
      {warnings.map((m) => (
        <p key={m} className="m-0">
          {m.startsWith("Warning:") ? m : `Warning: ${m}`}
        </p>
      ))}
    </div>
  );
}
