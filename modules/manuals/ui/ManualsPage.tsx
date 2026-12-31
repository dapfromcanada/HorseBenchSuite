import { useCallback, useMemo, useState, type ReactNode } from "react";
import { Link, useNavigate } from "react-router";
import { CheckboxField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FormMessage } from "@/components/app/FormPage";
import { ListCard, ListCards, ListCell, ListPage, ListTable } from "@/components/app/ListPage";
import { SearchRow } from "@/components/app/SearchRow";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { makeError } from "@/lib/errors";
import { useOnline } from "@/lib/offline";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { askManuals, loadManuals, searchManuals, specMessage, useCanManage, useLoad, useMe, type Hit, type ManualRow } from "./data";
import { manualsPaths } from "./paths";
import { checkQuestion, citeWords, dateWords, markParts, matchesManual, MESSAGES, statusBadge, WORDS, type Answer } from "./rules";

const SCREEN = "Manuals";

/**
 * Manuals (/m/manuals; SPEC "Screens": List page). Title, make, model, pages, status, added; a
 * search box with "Show archived"; "Add manual" (the main button) for a person with the
 * `manuals` switch. Typing in the search box narrows the list by title, make or model; "Search"
 * (or Enter) searches the pages themselves and shows "Search results": manual, page, the snippet
 * with the words marked; a hit opens that page. Under the list: "Ask the manuals" (everyone).
 * This is also the "Manuals" setup step's screen.
 */
export function ManualsPage() {
  const navigate = useNavigate();
  const canManage = useCanManage();
  const { business } = useMe();
  const [words, setWords] = useState("");
  const [showArchived, setShowArchived] = useState(false);
  const [hits, setHits] = useState<{ q: string; rows: Hit[] } | null>(null);
  const [searchError, setSearchError] = useState<string | null>(null);
  const [searching, setSearching] = useState(false);

  const { state, reload } = useLoad(useCallback(() => loadManuals(), []), "MANUALS-LIST", SCREEN);

  const rows = useMemo(() => {
    if (state.status !== "ready") return [];
    return state.data.filter((m) => (showArchived || !m.archived_at) && matchesManual(m, words));
  }, [state, words, showArchived]);

  const search = async () => {
    const q = words.trim();
    if (!q || searching) return;
    setSearching(true);
    setSearchError(null);
    try {
      setHits({ q, rows: await searchManuals(q) });
    } catch (e) {
      setHits(null);
      setSearchError(specMessage(e) ?? CANT_REACH_MESSAGE);
    }
    setSearching(false);
  };

  const actions = canManage ? (
    <Button variant="main" onClick={() => void navigate(manualsPaths.add)}>
      {WORDS.addButton}
    </Button>
  ) : null;

  if (state.status !== "ready") {
    return (
      <ListPage
        title={WORDS.listTitle}
        testId="screen-manuals"
        actions={state.status === "failed" ? <Button onClick={() => void reload()}>{WORDS.tryAgain}</Button> : actions}
        table={null}
        cards={null}
        empty={state.status === "failed" ? <ErrorBox error={state.error} /> : <Note>{WORDS.loading}</Note>}
      />
    );
  }

  const nothing =
    state.data.length === 0 ? (
      <Note testId="manuals-empty">{canManage ? WORDS.empty : WORDS.emptyCantAdd}</Note>
    ) : rows.length === 0 ? (
      <Note>{WORDS.noMatch}</Note>
    ) : undefined;

  const searchRow = (
    <form
      className="flex flex-col gap-4"
      onSubmit={(e) => {
        e.preventDefault();
        void search();
      }}
    >
      <SearchRow
        value={words}
        onChange={(v) => {
          setWords(v);
          if (!v.trim()) setHits(null);
        }}
        label={WORDS.searchLabel}
        id="manuals-search"
      >
        <CheckboxField
          id="manuals-show-archived"
          label={WORDS.showArchived}
          checked={showArchived}
          onChange={(e) => setShowArchived(e.target.checked)}
        />
      </SearchRow>
      <div className="flex flex-wrap gap-3">
        <Button variant="neutral" type="submit" disabled={searching || !words.trim()}>
          {WORDS.searchButton}
        </Button>
        {hits ? (
          <Button
            variant="neutral"
            onClick={() => {
              setHits(null);
              setWords("");
            }}
          >
            {WORDS.clearSearch}
          </Button>
        ) : null}
      </div>
    </form>
  );

  if (hits || searchError) {
    return (
      <div className="flex w-full flex-col gap-8">
        <ListPage
          title={WORDS.listTitle}
          testId="screen-manuals"
          actions={actions}
          search={searchRow}
          empty={
            searchError ? (
              <ErrorBox error={makeError(searchError, "MANUALS-SEARCH", SCREEN, business)} />
            ) : hits && hits.rows.length === 0 ? (
              <Note testId="manuals-no-hits">{WORDS.noHits}</Note>
            ) : undefined
          }
          table={<HitsTable rows={hits?.rows ?? []} />}
          cards={<HitsCards rows={hits?.rows ?? []} />}
        />
        <AskPanel />
      </div>
    );
  }

  return (
    <div className="flex w-full flex-col gap-8">
      <ListPage
        title={WORDS.listTitle}
        testId="screen-manuals"
        actions={actions}
        search={state.data.length > 0 ? searchRow : undefined}
        empty={nothing}
        table={
          <ListTable head={[WORDS.colTitle, WORDS.colStatus, WORDS.colMake, WORDS.colModel, WORDS.colPages, WORDS.colAdded]}>
            {rows.map((m) => (
              <tr key={m.id} data-testid="manual-row">
                <ListCell>
                  <ManualLink m={m} />
                </ListCell>
                <ListCell>
                  <Badge m={m} />
                </ListCell>
                <ListCell>{m.make ?? ""}</ListCell>
                <ListCell>{m.model ?? ""}</ListCell>
                <ListCell className="text-right">{m.pages ?? ""}</ListCell>
                <ListCell>{dateWords(m.created_at)}</ListCell>
              </tr>
            ))}
          </ListTable>
        }
        cards={
          <ListCards>
            {rows.map((m) => (
              <ListCard
                key={m.id}
                testId="manual-card"
                title={<ManualLink m={m} />}
                badge={<Badge m={m} />}
                facts={[[m.make, m.model].filter(Boolean).join(" "), m.pages ? `${m.pages} pages` : null, dateWords(m.created_at)]
                  .filter(Boolean)
                  .join(" · ")}
              />
            ))}
          </ListCards>
        }
      />
      {state.data.some((m) => m.status === "ready" && !m.archived_at) ? <AskPanel /> : <AskEmpty />}
    </div>
  );
}

function Note({ children, testId }: { children: ReactNode; testId?: string }) {
  return (
    <p data-testid={testId} className="m-0 text-body text-text-muted">
      {children}
    </p>
  );
}

function ManualLink({ m }: { m: ManualRow }) {
  return (
    <Link to={manualsPaths.manual(m.id)} className="text-text underline underline-offset-4 wrap-anywhere">
      {m.title}
    </Link>
  );
}

function Badge({ m }: { m: ManualRow }) {
  const b = statusBadge(m.status, m.archived_at);
  return <StatusBadge tone={b.tone} label={b.label} />;
}

/** The snippet with the words found marked (plain text pieces: React never reads them as HTML). */
export function Snippet({ text }: { text: string }) {
  return (
    <span className="wrap-anywhere">
      {markParts(text).map((p, i) =>
        p.marked ? (
          <mark key={i} className="rounded-control bg-warning-bg px-1 font-semibold text-warning-text">
            {p.text}
          </mark>
        ) : (
          <span key={i}>{p.text}</span>
        ),
      )}
    </span>
  );
}

function HitsTable({ rows }: { rows: Hit[] }) {
  if (rows.length === 0) return null;
  return (
    <ListTable head={[WORDS.colManual, WORDS.colPage, WORDS.colFound]}>
      {rows.map((h) => (
        <tr key={`${h.manual_id}-${h.page}`} data-testid="manual-hit">
          <ListCell>
            <Link to={manualsPaths.page(h.manual_id, h.page)} className="text-text underline underline-offset-4 wrap-anywhere">
              {h.title}
            </Link>
          </ListCell>
          <ListCell className="text-right">{h.page}</ListCell>
          <ListCell>
            <Snippet text={h.snippet} />
          </ListCell>
        </tr>
      ))}
    </ListTable>
  );
}

function HitsCards({ rows }: { rows: Hit[] }) {
  if (rows.length === 0) return null;
  return (
    <ListCards>
      {rows.map((h) => (
        <ListCard
          key={`${h.manual_id}-${h.page}`}
          testId="manual-hit-card"
          title={
            <Link to={manualsPaths.page(h.manual_id, h.page)} className="text-text underline underline-offset-4 wrap-anywhere">
              {`${h.title}, page ${h.page}`}
            </Link>
          }
          facts={<Snippet text={h.snippet} />}
        />
      ))}
    </ListCards>
  );
}

function AskEmpty() {
  return (
    <section className="flex flex-col gap-4" data-testid="manuals-ask">
      <h2 className="m-0 text-section font-semibold text-text">{WORDS.askTitle}</h2>
      <Note>{MESSAGES.addOne}</Note>
    </section>
  );
}

/**
 * Ask the manuals (SPEC "Screens"): a question box; the answer with its "From: <title>, page N"
 * links, or "I couldn't find that in your manuals." The ai service answers, logs and counts it.
 * Its own form: the page's one main button stays "Add manual", so Ask is a neutral button.
 */
export function AskPanel() {
  const online = useOnline();
  const [question, setQuestion] = useState("");
  const [problem, setProblem] = useState<string | null>(null);
  const [asking, setAsking] = useState(false);
  const [answer, setAnswer] = useState<Answer | null>(null);

  const ask = async () => {
    if (asking || !online) return;
    const why = checkQuestion(question);
    setProblem(why);
    if (why) return;
    setAsking(true);
    setAnswer(null);
    setAnswer(await askManuals(question.trim()));
    setAsking(false);
  };

  return (
    <section className="flex flex-col gap-4" data-testid="manuals-ask">
      <h2 className="m-0 text-section font-semibold text-text">{WORDS.askTitle}</h2>
      <form
        className="flex flex-col gap-4"
        onSubmit={(e) => {
          e.preventDefault();
          void ask();
        }}
      >
        {!online ? <FormMessage>{MESSAGES.offline}</FormMessage> : null}
        <Field
          id="manuals-question"
          label={WORDS.askLabel}
          value={question}
          error={problem}
          autoComplete="off"
          onChange={(e) => {
            setQuestion(e.target.value);
            if (problem) setProblem(null);
          }}
        />
        <div>
          <Button variant="neutral" type="submit" disabled={asking || !online}>
            {asking ? WORDS.asking : WORDS.askButton}
          </Button>
        </div>
      </form>
      {answer ? (
        <div className="flex flex-col gap-3" data-testid="manuals-answer">
          <FormMessage>{answer.message}</FormMessage>
          {answer.cites.map((c) => (
            <Link
              key={`${c.manual_id}-${c.page}`}
              to={manualsPaths.page(c.manual_id, c.page)}
              className="text-body text-text underline underline-offset-4 wrap-anywhere"
              data-testid="manuals-cite"
            >
              {citeWords(c)}
            </Link>
          ))}
        </div>
      ) : null}
    </section>
  );
}
