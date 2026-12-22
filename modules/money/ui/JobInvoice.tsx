import { useCallback, useEffect, useState } from "react";
import { Link, useNavigate } from "react-router";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Button } from "@/components/ui/button";
import type { AppError } from "@/lib/errors";
import { db, must, networkError, saveError, useBusiness, useCanBill } from "./data";
import { loadJobBilling } from "./JobBilling";
import { InvoiceBadge } from "./parts";
import { paths } from "./paths";
import { dollars, invoiceTitle } from "./rules";

type JobInvoiceView = {
  job_id: string;
  invoice_id: string;
  number: number | null;
  status: string;
  total_cents: number;
  balance_cents: number;
  paid: boolean;
  overdue: boolean;
  currency: string;
};

/**
 * money's piece on jobs' Job page (SPEC "Screens": Job page piece; seam with jobs by mail
 * 2026-12-09): jobs places it as the side panel's "Invoice" fact, for someone with billing (slice 5.1).
 *   - an invoice (not void): "Invoice 2326" (a draft: "Draft invoice"), linked; its badge; and
 *     what's still owing on an approved one;
 *   - no invoice, job done: "Make invoice" (money_draft_from_job), then the new draft opens; a job
 *     made from a quote says "Make final invoice" (slice 5.6: the final subtracts what was billed);
 *   - no invoice, job not done: "—".
 * A neutral button, so the Job page's one main button stays jobs'. Nothing for anyone without billing (useCanBill).
 */
export function JobInvoice({
  jobId,
  jobNumber,
  jobStatus,
  onChanged,
}: {
  jobId: string;
  jobNumber: number;
  jobStatus: string;
  /** jobs' quiet reload, called after a draft is made (before the draft opens). */
  onChanged?: () => void;
}) {
  const canBill = useCanBill();
  const business = useBusiness();
  const navigate = useNavigate();
  const [found, setFound] = useState<JobInvoiceView | null | undefined>(undefined);
  // Slice 5.6: a job made from a quote gets its final invoice (it subtracts deposits and progress).
  const [fromQuote, setFromQuote] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const screen = `Job ${jobNumber}`;

  const load = useCallback(async () => {
    try {
      const r = await db()
        .from("money_job_invoice_v1")
        .select("job_id, invoice_id, number, status, total_cents, balance_cents, paid, overdue, currency")
        .eq("job_id", jobId)
        .maybeSingle();
      setFound(must(r) as JobInvoiceView | null);
      setFromQuote((await loadJobBilling(jobId)) !== null);
    } catch {
      setFound(undefined);
      setError(networkError("JOB-INVOICE-LOAD", screen, business));
    }
  }, [jobId, screen, business]);
  useEffect(() => {
    if (canBill) void load();
  }, [canBill, load]);

  if (!canBill) return null;

  const make = async () => {
    if (busy) return;
    setBusy(true);
    setError(null);
    try {
      const { data, error: e } = await db().rpc("money_draft_from_job", { job_id: jobId });
      if (e || !data) {
        setError(saveError(e, "invoice", "JOB-INVOICE-MAKE", screen, business));
        return;
      }
      onChanged?.();
      void navigate(paths.invoice(data as string));
    } catch {
      setError(networkError("JOB-INVOICE-MAKE", screen, business));
    } finally {
      setBusy(false);
    }
  };

  if (found) {
    return (
      <span className="inline-flex flex-wrap items-center gap-2" data-testid="job-invoice">
        <Link to={paths.invoice(found.invoice_id)} className="text-text underline underline-offset-4">
          {invoiceTitle(found.number)}
        </Link>
        <InvoiceBadge invoice={found} />
        {found.status === "approved" && found.balance_cents > 0 ? <span>{dollars(found.balance_cents, found.currency)} owing</span> : null}
      </span>
    );
  }
  return (
    <span className="flex flex-col gap-2" data-testid="job-invoice">
      {error ? <ErrorBox error={error} /> : null}
      {found === null && jobStatus === "done" ? (
        <span>
          <Button variant="neutral" disabled={busy} onClick={() => void make()} data-testid="make-invoice">
            {busy ? "Making invoice…" : fromQuote ? "Make final invoice" : "Make invoice"}
          </Button>
        </span>
      ) : found === null ? (
        "—"
      ) : null}
    </span>
  );
}
