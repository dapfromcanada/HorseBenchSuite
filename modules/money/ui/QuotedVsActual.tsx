import { useCallback, useEffect, useState } from "react";
import { ErrorBox } from "@/components/app/ErrorBox";
import { ListCell, ListTable } from "@/components/app/ListPage";
import type { AppError } from "@/lib/errors";
import { db, must, networkError, useBusiness } from "./data";
import { Note } from "./parts";
import { useCanQuote, useQuotesRequired } from "./quoteData";
import { differenceWords, dollars, estimateWords, QVA_HIDDEN, QVA_ROWS, qvaLeftOutWords, qvaRowNote, qvaRowShown, qvaTotal } from "./rules";

type Row = {
  kind: string;
  position: number;
  quoted_cents: number;
  quoted_hours: number | null;
  actual_cents: number | null;
  actual_hours: number | null;
  actual_cost_cents: number | null;
  difference_cents: number | null;
  currency: string | null;
  time_and_materials: boolean | null;
  estimate_cents: number | null;
};

/**
 * money's "Quoted vs actual" tab for jobs' Job page (slice 5.6): for a job made from a quote, one
 * row per kind (Labour, Material, Outside, Permits, Other) and Total; columns Quoted, Actual and
 * Difference. Labour shows hours too. Each cell holds one amount: under Material's name is its cost
 * (only with `see_cost`), under Outside's that its actual is cost, before markup. An
 * actual the person can't read is blank from the database (labour: `see_others_time` until the job is
 * done; material: `see_sale_prices`; outside: `see_cost` and `billing`; permits: `see_cost` and `jobs`
 * or `schedule`); then the Total's actual and difference are blank too, and a line under the table says
 * so. Otherwise a line names the quoted rows the difference leaves out, with no actual to compare.
 * On a time and materials job a row with nothing quoted has a blank quoted and difference; with an
 * estimate, the Total's quoted says it ("Estimate $3,333") and its difference compares to it. Over and
 * under are said in words ("$1,200.00 over"), not colour alone. Nothing for anyone without `quotes`,
 * when Quotes required is off, or for a job with no quote.
 */
export function QuotedVsActual({ jobId, jobNumber }: { jobId: string; jobNumber: number }) {
  const canQuote = useCanQuote();
  const required = useQuotesRequired();
  const business = useBusiness();
  const [rows, setRows] = useState<Row[] | null>(null);
  const [error, setError] = useState<AppError | null>(null);
  const screen = `Job ${jobNumber}`;

  const load = useCallback(async () => {
    try {
      const r = await db()
        .from("money_quoted_vs_actual_v1")
        .select("kind, position, quoted_cents, quoted_hours, actual_cents, actual_hours, actual_cost_cents, difference_cents, currency, time_and_materials, estimate_cents")
        .eq("job_id", jobId)
        .order("position");
      setRows((must(r) ?? []) as Row[]);
      setError(null);
    } catch {
      setError(networkError("JOB-QVA-LOAD", screen, business));
    }
  }, [jobId, screen, business]);
  useEffect(() => {
    if (canQuote && required) void load();
  }, [canQuote, required, load]);

  if (!canQuote || required !== true) return null;
  if (error) return <ErrorBox error={error} />;
  if (rows === null) return null;
  if (rows.length === 0) return <Note testId="qva-empty">This job wasn't made from a quote.</Note>;

  const currency = rows[0]?.currency ?? "CAD";
  const money = (c: number | null) => (c === null ? "—" : dollars(c, currency));
  const hours = (h: number | null) => (h === null ? "" : ` (${Number(h)} h)`);
  const { quoted, actual, difference, hidden, leftOut } = qvaTotal(rows);
  const estimate = rows[0]?.estimate_cents ?? null;
  const right = "text-right tabular-nums";

  return (
    <div data-testid="quoted-vs-actual">
      <ListTable head={["", "Quoted ($)", "Actual ($)", "Difference"]}>
        {rows.map(qvaRowShown).map((r) => (
          <tr key={r.kind} data-testid={`qva-${r.kind}`}>
            <ListCell className="font-medium">
              {QVA_ROWS[r.kind] ?? r.kind}
              {qvaRowNote(r, currency) ? <span className="block text-note font-normal text-text-muted">{qvaRowNote(r, currency)}</span> : null}
            </ListCell>
            <ListCell className={right}>
              {money(r.quoted_cents)}
              {r.kind === "labour" ? hours(r.quoted_hours) : ""}
            </ListCell>
            <ListCell className={right}>
              {money(r.actual_cents)}
              {r.kind === "labour" ? hours(r.actual_hours) : ""}
            </ListCell>
            <ListCell className={right}>{differenceWords(r.difference_cents, currency)}</ListCell>
          </tr>
        ))}
        <tr data-testid="qva-total">
          <ListCell className="font-medium">Total</ListCell>
          <ListCell className={`${right} font-medium`}>{estimate === null ? money(quoted) : estimateWords(estimate, currency)}</ListCell>
          <ListCell className={`${right} font-medium`}>{money(actual)}</ListCell>
          <ListCell className={`${right} font-medium`}>{differenceWords(difference, currency)}</ListCell>
        </tr>
      </ListTable>
      {hidden || leftOut.length > 0 ? (
        <div className="mt-3">
          {hidden ? (
            <Note testId="qva-hidden">{QVA_HIDDEN}</Note>
          ) : (
            <Note testId="qva-left-out">{qvaLeftOutWords(leftOut)}</Note>
          )}
        </div>
      ) : null}
    </div>
  );
}
