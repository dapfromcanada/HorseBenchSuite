import { useCallback, useEffect, useState } from "react";
import { ErrorBox } from "@/components/app/ErrorBox";
import { ListCell, ListTable } from "@/components/app/ListPage";
import type { AppError } from "@/lib/errors";
import { db, must, networkError, useBusiness } from "./data";
import { Note } from "./parts";
import { useCanQuote, useQuotesRequired } from "./quoteData";
import { differenceWords, dollars, QVA_ROWS } from "./rules";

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
};

/**
 * money's "Quoted vs actual" tab for jobs' Job page (slice 5.6): for a job made from a quote, one
 * row per kind (Labour, Material, Outside, Permits, Other) and Total; columns Quoted, Actual and
 * Difference. Labour shows hours too; Material shows its cost, and Outside and Permits their actual
 * cost, only with `see_cost`, and Permits also only with `jobs` or `schedule` (the database leaves
 * them blank otherwise). Over and under are said in
 * words ("$1,200.00 over"), not colour alone. Nothing for anyone without `quotes`, when Quotes
 * required is off, or for a job with no quote.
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
        .select("kind, position, quoted_cents, quoted_hours, actual_cents, actual_hours, actual_cost_cents, difference_cents, currency")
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
  const quoted = rows.reduce((s, r) => s + r.quoted_cents, 0);
  const actual = rows.reduce((s, r) => s + (r.actual_cents ?? 0), 0);
  // Only rows with an actual count toward the difference (Other, and costs the person can't see, have none).
  const difference = rows.reduce((s, r) => s + (r.difference_cents ?? 0), 0);
  const right = "text-right tabular-nums";

  return (
    <div data-testid="quoted-vs-actual">
      <ListTable head={["", "Quoted ($)", "Actual ($)", "Difference"]}>
        {rows.map((r) => (
          <tr key={r.kind} data-testid={`qva-${r.kind}`}>
            <ListCell className="font-medium">{QVA_ROWS[r.kind] ?? r.kind}</ListCell>
            <ListCell className={right}>
              {money(r.quoted_cents)}
              {r.kind === "labour" ? hours(r.quoted_hours) : ""}
            </ListCell>
            <ListCell className={right}>
              {money(r.actual_cents)}
              {r.kind === "labour" ? hours(r.actual_hours) : ""}
              {r.kind === "material" && r.actual_cost_cents !== null ? (
                <span className="block text-note text-text-muted">Cost {money(r.actual_cost_cents)}</span>
              ) : null}
            </ListCell>
            <ListCell className={right}>{differenceWords(r.difference_cents, currency)}</ListCell>
          </tr>
        ))}
        <tr data-testid="qva-total">
          <ListCell className="font-medium">Total</ListCell>
          <ListCell className={`${right} font-medium`}>{money(quoted)}</ListCell>
          <ListCell className={`${right} font-medium`}>{money(actual)}</ListCell>
          <ListCell className={`${right} font-medium`}>{differenceWords(difference, currency)}</ListCell>
        </tr>
      </ListTable>
    </div>
  );
}
