import { useCallback, useState } from "react";
import { useNavigate } from "react-router";
import { useFrame } from "@/components/app/AppFrame";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { ListCard, ListCards, ListCell, ListTable } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { makeError } from "@/lib/errors";
import { useOnline } from "@/lib/offline";
import { askService, loadMyQuestions, loadUsage, useLoad, useMe } from "./data";
import { aiPaths } from "./paths";
import {
  canSeeTotal,
  canSeeUsage,
  cellText,
  checkQuestion,
  dateWords,
  MESSAGES,
  rowColumns,
  statusBadge,
  usedLine,
  WORDS,
  type AskResult,
} from "./rules";

const SCREEN = "Ask";

/**
 * The Ask page (modules/ai/SPEC.md "Screens"; Form layout with a list under it): a question box
 * and the Ask button; the answer in plain words; "How I got this" opens the query and its rows as
 * a table; "Ask another"; the person's own past questions, newest first. Admin and office see
 * "Used this month: $3.10 of $10.00"; the admin also gets "See usage". Offline: "Asking needs a
 * connection." Everyone can ask; the service runs the query as them.
 */
export function AskPage() {
  const navigate = useNavigate();
  const online = useOnline();
  const { userId, role, business } = useMe();
  const [question, setQuestion] = useState("");
  const [problem, setProblem] = useState<string | null>(null);
  const [asking, setAsking] = useState(false);
  const [result, setResult] = useState<AskResult | null>(null);
  const [showHow, setShowHow] = useState(false);

  const usage = useLoad(useCallback(() => (canSeeTotal(role) ? loadUsage() : Promise.resolve(null)), [role]), "AI-USAGE", SCREEN);
  const past = useLoad(useCallback(() => (userId ? loadMyQuestions(userId) : Promise.resolve([])), [userId]), "AI-PAST", SCREEN);

  const ask = async () => {
    if (asking || !online) return;
    const why = checkQuestion(question);
    setProblem(why);
    if (why) return;
    setAsking(true);
    setResult(null);
    setShowHow(false);
    const r = await askService(question.trim());
    setResult(r);
    setAsking(false);
    void usage.reload();
    void past.reload();
  };

  const askAnother = () => {
    setQuestion("");
    setProblem(null);
    setResult(null);
    setShowHow(false);
  };

  const used = usage.state.status === "ready" && usage.state.data ? usage.state.data : null;

  return (
    <div className="flex w-full flex-col gap-8" data-testid="screen-ai-ask">
      <FormPage
        title={WORDS.askTitle}
        onSubmit={() => void ask()}
        actions={
          <>
            {canSeeUsage(role) ? (
              <Button variant="neutral" onClick={() => void navigate(aiPaths.usage)}>
                {WORDS.seeUsage}
              </Button>
            ) : null}
            {result ? (
              <Button variant="neutral" onClick={askAnother}>
                {WORDS.askAnother}
              </Button>
            ) : null}
            <Button variant="main" type="submit" form={FORM_ID} disabled={asking || !online}>
              {asking ? WORDS.asking : WORDS.askButton}
            </Button>
          </>
        }
      >
        {used ? (
          <p className="m-0 text-body text-text-muted" data-testid="ai-used">
            {usedLine(used.used_cents, used.allowance_cents)}
          </p>
        ) : null}
        {!online ? <FormMessage>{MESSAGES.offline}</FormMessage> : null}
        <Field
          id="ai-question"
          label={WORDS.questionLabel}
          value={question}
          error={problem}
          autoComplete="off"
          onChange={(e) => {
            setQuestion(e.target.value);
            if (problem) setProblem(null);
          }}
          onBlur={() => {
            if (question) setProblem(checkQuestion(question));
          }}
        />
        {result ? <Answer result={result} business={business} showHow={showHow} onToggle={() => setShowHow((s) => !s)} /> : null}
      </FormPage>

      <PastQuestions state={past.state} />
    </div>
  );
}

function Answer({
  result,
  business,
  showHow,
  onToggle,
}: {
  result: AskResult;
  business: string | null;
  showHow: boolean;
  onToggle: () => void;
}) {
  if (result.status === "error" && result.message === MESSAGES.broken) {
    return <ErrorBox error={makeError(MESSAGES.broken, "AI-NOT-WORKING", SCREEN, business)} />;
  }
  if (result.status !== "answered") {
    return (
      <div data-testid="ai-answer">
        <FormMessage>{result.message}</FormMessage>
      </div>
    );
  }
  const rows = result.rows ?? [];
  const columns = rowColumns(rows);
  return (
    <div className="flex flex-col gap-4" data-testid="ai-answer">
      <FormMessage>{result.message}</FormMessage>
      <div>
        <Button variant="neutral" onClick={onToggle} aria-expanded={showHow}>
          {showHow ? WORDS.hideHow : WORDS.howIGotThis}
        </Button>
      </div>
      {showHow ? (
        <div className="flex flex-col gap-4" data-testid="ai-how">
          <div className="flex flex-col gap-2">
            <span className="text-body font-medium text-text-muted">{WORDS.queryLabel}</span>
            <pre className="m-0 overflow-x-auto whitespace-pre-wrap rounded-control border border-border bg-surface p-3 font-mono text-note text-text">
              {result.sql}
            </pre>
          </div>
          <div className="flex flex-col gap-2">
            <span className="text-body font-medium text-text-muted">{WORDS.rowsLabel}</span>
            <div className="overflow-x-auto">
              <ListTable head={columns}>
                {rows.map((r, i) => (
                  <tr key={i}>
                    {columns.map((c) => (
                      <ListCell key={c}>{cellText(r[c])}</ListCell>
                    ))}
                  </tr>
                ))}
              </ListTable>
            </div>
          </div>
        </div>
      ) : null}
    </div>
  );
}

function PastQuestions({ state }: { state: ReturnType<typeof useLoad<import("./data").PastQuestion[]>>["state"] }) {
  const { layout } = useFrame();
  return (
    <section className="flex flex-col gap-4" data-testid="ai-past">
      <h2 className="m-0 text-section font-semibold text-text">{WORDS.pastTitle}</h2>
      {state.status === "loading" ? null : state.status === "failed" ? (
        <ErrorBox error={state.error} />
      ) : state.data.length === 0 ? (
        <p className="m-0 text-body text-text-muted">{WORDS.pastEmpty}</p>
      ) : layout === "touch" ? (
        <ListCards>
          {state.data.map((q) => {
            const b = statusBadge(q.status);
            return (
              <ListCard
                key={q.id}
                testId={`ai-past-${q.id}`}
                title={q.question}
                badge={<StatusBadge tone={b.tone} label={b.label} />}
                facts={[q.answer, dateWords(q.created_at)].filter(Boolean).join(" · ")}
              />
            );
          })}
        </ListCards>
      ) : (
        <ListTable head={[WORDS.colQuestion, WORDS.colStatus, WORDS.colAnswer, WORDS.colDate]}>
          {state.data.map((q) => {
            const b = statusBadge(q.status);
            return (
              <tr key={q.id} data-testid={`ai-past-${q.id}`}>
                <ListCell className="font-semibold">{q.question}</ListCell>
                <ListCell>
                  <StatusBadge tone={b.tone} label={b.label} />
                </ListCell>
                <ListCell className="text-text-muted">{q.answer ?? ""}</ListCell>
                <ListCell>{dateWords(q.created_at)}</ListCell>
              </tr>
            );
          })}
        </ListTable>
      )}
    </section>
  );
}
