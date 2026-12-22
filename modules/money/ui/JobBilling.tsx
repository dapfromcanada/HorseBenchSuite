import { useCallback, useEffect, useState } from "react";
import { Link, useNavigate } from "react-router";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Button } from "@/components/ui/button";
import type { AppError } from "@/lib/errors";
import { db, INVOICE_COLUMNS, must, networkError, useBusiness, useCanBill, type InvoiceView } from "./data";
import { InvoiceBadge, KindBadge, Note, WarningBox } from "./parts";
import { paths } from "./paths";
import { dollars, printTitle } from "./rules";

/** money_job_billing_v1: one row per job made from a quote (people with billing). */
export type JobBillingView = {
  job_id: string;
  quote_id: string;
  quote_label: string;
  style: string;
  set_price: boolean;
  agreed_cents: number | null;
  estimate_cents: number | null;
  billed_cents: number;
  left_cents: number | null;
  deposit_invoice_id: string | null;
  final_invoice_id: string | null;
  final_made: boolean;
  can_add_steps: boolean;
  warning: string | null;
  words: string;
  currency: string | null;
};
export const JOB_BILLING_COLUMNS =
  "job_id, quote_id, quote_label, style, set_price, agreed_cents, estimate_cents, billed_cents, left_cents, deposit_invoice_id, final_invoice_id, final_made, can_add_steps, warning, words, currency";

/** The job's billing row, or null for a job with no quote (or someone without billing). */
export async function loadJobBilling(jobId: string): Promise<JobBillingView | null> {
  return must(await db().from("money_job_billing_v1").select(JOB_BILLING_COLUMNS).eq("job_id", jobId).maybeSingle()) as JobBillingView | null;
}

/**
 * money's "Billing" piece for jobs' Job page (slice 5.6). Only for someone with billing, on a job
 * made from a quote (a job with no quote shows nothing, and bills as before):
 *   - "Agreed $21,150.00 · Billed $13,845.00 · Left $7,305.00" (time and materials: the estimate),
 *     and a warning once billing passes the estimate;
 *   - the job's deposit and progress invoices (not void), each linked, with its badges and total;
 *   - Make deposit invoice (no deposit yet) and Make progress invoice, while the job isn't cancelled
 *     and has no final invoice. Make final invoice is JobInvoice's button on a done job.
 * Neutral buttons, so the Job page's one main button stays jobs'.
 */
export function JobBilling({ jobId, jobNumber }: { jobId: string; jobNumber: number }) {
  const canBill = useCanBill();
  const business = useBusiness();
  const navigate = useNavigate();
  const [row, setRow] = useState<JobBillingView | null | undefined>(undefined);
  const [steps, setSteps] = useState<InvoiceView[]>([]);
  const [error, setError] = useState<AppError | null>(null);
  const screen = `Job ${jobNumber}`;

  const load = useCallback(async () => {
    try {
      const [b, s] = await Promise.all([
        loadJobBilling(jobId),
        db().from("money_invoice_v1").select(INVOICE_COLUMNS).eq("job_id", jobId).in("kind", ["deposit", "progress"]).neq("status", "void").order("created_at"),
      ]);
      setRow(b);
      setSteps((must(s) ?? []) as InvoiceView[]);
      setError(null);
    } catch {
      setError(networkError("JOB-BILLING-LOAD", screen, business));
    }
  }, [jobId, screen, business]);
  useEffect(() => {
    if (canBill) void load();
  }, [canBill, load]);

  if (!canBill || row === null) return null;
  if (row === undefined) return error ? <ErrorBox error={error} /> : null;
  const money = (c: number) => dollars(c, row.currency ?? "CAD");

  return (
    <div className="flex flex-col gap-4" data-testid="job-billing">
      {error ? <ErrorBox error={error} /> : null}
      <p className="m-0 text-body text-text" data-testid="job-billing-words">
        {row.words}
      </p>
      <WarningBox warnings={row.warning ? [row.warning] : []} testId="job-billing-warning" />
      {steps.length === 0 ? (
        <Note testId="job-billing-empty">No deposit or progress invoices.</Note>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0">
          {steps.map((s) => (
            <li key={s.id} className="flex flex-wrap items-center gap-2 text-body text-text" data-testid="job-billing-invoice">
              <Link to={paths.invoice(s.id)} className="text-text underline underline-offset-4">
                {printTitle(s)}
              </Link>
              <KindBadge invoice={s} />
              <InvoiceBadge invoice={s} />
              <span className="tabular-nums">{money(s.total_cents)}</span>
            </li>
          ))}
        </ul>
      )}
      {row.can_add_steps ? (
        <div className="flex flex-wrap gap-2">
          {!row.deposit_invoice_id ? (
            <Button variant="neutral" data-testid="make-deposit" onClick={() => void navigate(paths.newDeposit(jobId))}>
              Make deposit invoice
            </Button>
          ) : null}
          <Button variant="neutral" data-testid="make-progress" onClick={() => void navigate(paths.newProgress(jobId))}>
            Make progress invoice
          </Button>
        </div>
      ) : null}
    </div>
  );
}
