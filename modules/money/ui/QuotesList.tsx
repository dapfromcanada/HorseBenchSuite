import { useCallback, useMemo, useState } from "react";
import { Link, useNavigate } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { ListCard, ListCards, ListCell, ListPage, ListTable } from "@/components/app/ListPage";
import { SearchRow } from "@/components/app/SearchRow";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { dateWords, db, must, useLoad } from "./data";
import { Note } from "./parts";
import { paths } from "./paths";
import { QUOTE_COLUMNS, useCanQuote, useQuotesRequired, type QuoteView } from "./quoteData";
import { matchesQuoteSearch, QUOTE_STATUS_BADGE } from "./quoteRules";
import { QUOTE_MESSAGES, quoteListTotalWords } from "./rules";

const SCREEN = "Quotes";

/**
 * Quotes (slice 5.5, List page): number, status, customer, title, good until, total; drafts and
 * newest first. Search by number, customer or title; filter by status. "New quote" is the main
 * button. Only with `quotes`; anyone else is told so (the database shows them nothing). With
 * "Quotes required" off, quotes show nowhere: the page says so.
 */
export function QuotesList() {
  const canQuote = useCanQuote();
  const required = useQuotesRequired();
  const navigate = useNavigate();
  const [search, setSearch] = useState("");
  const [status, setStatus] = useState("");

  const load = useCallback(async (): Promise<QuoteView[]> => {
    const rows = (must(await db().from("money_quote_v1").select(QUOTE_COLUMNS)) ?? []) as QuoteView[];
    const rank = (q: QuoteView) => (q.status === "draft" ? 0 : 1);
    return rows.sort((a, b) => rank(a) - rank(b) || b.number - a.number);
  }, []);
  const { state, reload } = useLoad(load, "QUOTES-LIST", SCREEN, "We couldn't find your quotes.");

  const rows = useMemo(() => {
    if (state.status !== "ready") return [];
    return state.data.filter((q) => (!status || q.status === status) && matchesQuoteSearch(q, search));
  }, [state, search, status]);

  if (!canQuote) {
    return <ListPage title={SCREEN} testId="screen-quotes" table={null} cards={null} empty={<Note>{QUOTE_MESSAGES.noQuotes}</Note>} />;
  }
  if (required === false) {
    return (
      <ListPage
        title={SCREEN}
        testId="screen-quotes"
        table={null}
        cards={null}
        empty={<Note testId="quotes-off">Quotes are turned off. An admin can turn them on in Money settings.</Note>}
      />
    );
  }

  const actions = (
    <Button variant="main" data-testid="new-quote" onClick={() => void navigate(paths.newQuote)}>
      New quote
    </Button>
  );

  if (state.status !== "ready") {
    return (
      <ListPage
        title={SCREEN}
        testId="screen-quotes"
        actions={state.status === "failed" ? <Button onClick={() => void reload()}>Try again</Button> : actions}
        table={null}
        cards={null}
        empty={state.status === "failed" ? <ErrorBox error={state.error} /> : <Note>Loading…</Note>}
      />
    );
  }

  const link = (q: QuoteView) => (
    <Link to={paths.quote(q.id)} className="text-text underline underline-offset-4">
      {q.label}
    </Link>
  );
  const badge = (q: QuoteView) => {
    const b = QUOTE_STATUS_BADGE[q.status] ?? { label: q.status, tone: "neutral" as const };
    return <StatusBadge tone={b.tone} label={b.label} />;
  };
  const nothing =
    state.data.length === 0 ? (
      <Note testId="quotes-empty">No quotes yet. Choose New quote.</Note>
    ) : rows.length === 0 ? (
      <Note>No quotes match. Try other words, or another status.</Note>
    ) : undefined;

  return (
    <ListPage
      title={SCREEN}
      testId="screen-quotes"
      actions={actions}
      search={
        state.data.length > 0 ? (
          <SearchRow value={search} onChange={setSearch} label="Search by quote number, customer or title">
            <SelectField
              id="quote-status"
              label="Status"
              placeholder="All statuses"
              options={Object.entries(QUOTE_STATUS_BADGE).map(([value, b]) => ({ value, label: b.label }))}
              value={status}
              onChange={(e) => setStatus(e.target.value)}
            />
          </SearchRow>
        ) : undefined
      }
      empty={nothing}
      table={
        <ListTable head={["Quote", "Status", "Customer", "Title", "Good until", "Total ($)"]}>
          {rows.map((q) => (
            <tr key={q.id} data-testid="quote-row">
              <ListCell>{link(q)}</ListCell>
              <ListCell>{badge(q)}</ListCell>
              <ListCell>{q.customer_name ?? ""}</ListCell>
              <ListCell className="wrap-anywhere">{q.title}</ListCell>
              <ListCell>{dateWords(q.good_until)}</ListCell>
              <ListCell className="text-right tabular-nums">{quoteListTotalWords(q)}</ListCell>
            </tr>
          ))}
        </ListTable>
      }
      cards={
        <ListCards>
          {rows.map((q) => (
            <ListCard
              key={q.id}
              testId="quote-card"
              title={link(q)}
              badge={badge(q)}
              facts={<span className="wrap-anywhere">{[q.customer_name ?? "", q.title, quoteListTotalWords(q)].filter(Boolean).join(" · ")}</span>}
            />
          ))}
        </ListCards>
      }
    />
  );
}
