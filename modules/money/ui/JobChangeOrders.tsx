import { useCallback, useEffect, useState } from "react";
import { Link, useNavigate } from "react-router";
import { ErrorBox } from "@/components/app/ErrorBox";
import { ListCell, ListTable } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import type { AppError } from "@/lib/errors";
import { db, must, networkError, useBusiness } from "./data";
import { Note } from "./parts";
import { paths } from "./paths";
import { CHANGE_ORDER_COLUMNS, useCanQuote, useQuotesRequired, type ChangeOrderView } from "./quoteData";
import { openQuoteWords, QUOTE_STATUS_BADGE } from "./quoteRules";
import { dollars } from "./rules";

type Agreed = { quote_id: string | null; quote_number: string | null; agreed_cents: number; currency: string; words: string };

/**
 * money's "Change orders" tab piece for jobs' Job page (slice 5.5). jobs places it as a tab:
 *   - the job's agreed total, "Quoted $17,950 + CO-1 $1,250 = $19,200" (money_job_agreed_v1),
 *     with a link to the quote;
 *   - its change orders: CO-n, title, status, total, linked to each;
 *   - "New change order" while the job is open (not done or cancelled).
 * Nothing for anyone without `quotes`, or when Quotes required is off.
 */
export function JobChangeOrders({ jobId, jobNumber, jobStatus }: { jobId: string; jobNumber: number; jobStatus: string }) {
  const canQuote = useCanQuote();
  const required = useQuotesRequired();
  const business = useBusiness();
  const navigate = useNavigate();
  const [rows, setRows] = useState<ChangeOrderView[] | null>(null);
  const [agreed, setAgreed] = useState<Agreed | null>(null);
  const [error, setError] = useState<AppError | null>(null);
  const screen = `Job ${jobNumber}`;

  const load = useCallback(async () => {
    try {
      const [cos, ag] = await Promise.all([
        db().from("money_change_order_v1").select(CHANGE_ORDER_COLUMNS).eq("job_id", jobId).order("number"),
        db().from("money_job_agreed_v1").select("quote_id, quote_number, agreed_cents, currency, words").eq("job_id", jobId).maybeSingle(),
      ]);
      setRows((must(cos) ?? []) as ChangeOrderView[]);
      setAgreed(must(ag) as Agreed | null);
      setError(null);
    } catch {
      setError(networkError("JOB-CHANGE-ORDERS-LOAD", screen, business));
    }
  }, [jobId, screen, business]);
  useEffect(() => {
    if (canQuote && required) void load();
  }, [canQuote, required, load]);

  if (!canQuote || required !== true) return null;
  const open = jobStatus !== "done" && jobStatus !== "cancelled";

  return (
    <div className="flex flex-col gap-4" data-testid="job-change-orders">
      {error ? <ErrorBox error={error} /> : null}
      {agreed ? (
        <p className="m-0 text-body text-text" data-testid="job-agreed">
          {agreed.words}
          {agreed.quote_id ? (
            <>
              {" "}
              <Link to={paths.quote(agreed.quote_id)} className="text-text underline underline-offset-4">
                {openQuoteWords(agreed.quote_number ?? "")}
              </Link>
            </>
          ) : null}
        </p>
      ) : null}
      {open ? (
        <div>
          <Button variant="neutral" data-testid="new-change-order" onClick={() => void navigate(paths.newChangeOrder(jobId))}>
            New change order
          </Button>
        </div>
      ) : null}
      {rows === null ? null : rows.length === 0 ? (
        <Note testId="job-change-orders-empty">No change orders.</Note>
      ) : (
        <ListTable head={["Change order", "Title", "Status", "Total ($)"]}>
          {rows.map((c) => {
            const b = QUOTE_STATUS_BADGE[c.status] ?? { label: c.status, tone: "neutral" as const };
            return (
              <tr key={c.id} data-testid="job-change-order">
                <ListCell>
                  <Link to={paths.changeOrder(c.id)} className="text-text underline underline-offset-4">
                    {c.label}
                  </Link>
                </ListCell>
                <ListCell>{c.title}</ListCell>
                <ListCell>
                  <StatusBadge tone={b.tone} label={b.label} />
                </ListCell>
                <ListCell className="text-right tabular-nums">{dollars(c.total_cents, c.currency)}</ListCell>
              </tr>
            );
          })}
        </ListTable>
      )}
    </div>
  );
}
