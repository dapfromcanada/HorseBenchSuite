import { useCallback, useState, type ChangeEvent } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { DetailPage } from "@/components/app/DetailPage";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FormPage } from "@/components/app/FormPage";
import { ListCell, ListTable } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import type { AppError } from "@/lib/errors";
import { dateWords, db, networkError, saveError, shopToday, useBusiness, useLoad } from "./data";
import { Note, NotReady, WarningBox } from "./parts";
import { paths, type ParentRef } from "./paths";
import {
  addQuoteDocument,
  loadChangeOrder,
  loadJobNumber,
  loadNames,
  loadParts,
  loadQuote,
  quoteDocumentLink,
  useCanApproveQuotes,
  useCanQuote,
  useWorkOrdersOn,
  type ChangeOrderView,
  type PlannedRow,
  type QuoteDocRow,
  type QuoteLineRow,
  type QuoteView,
} from "./quoteData";
import { ANSWER_HOW, PLANNED_KINDS, QUOTE_LINE_KINDS, QUOTE_STATUS_BADGE, quoteButtons, STYLE_WORDS } from "./quoteRules";
import { approveMessage, approveTitle, dollars, jobLinkWords, makeJobMessage, qtyWords, QUOTE_MESSAGES, quoteTotalWords } from "./rules";

type Data = {
  ref: ParentRef;
  quote: QuoteView | null;
  co: ChangeOrderView | null;
  /** The change order's job number; null for a quote, or when it can't be read. */
  jobNumber: number | null;
  lines: QuoteLineRow[];
  planned: PlannedRow[];
  docs: QuoteDocRow[];
  names: Record<string, string>;
  today: string;
};
type Asking = null | "approve" | "delete" | "answer" | "make_job" | { removeLine: QuoteLineRow } | { removePlanned: PlannedRow };

const dash = (v: string | null | undefined) => (v && v.trim() ? v : "—");

/**
 * A quote's page, or a change order's (slice 5.5, Detail page; they share it). Facts: customer,
 * site, machine, job type, style and price, good until, the customer's answer, the job. Tabs:
 * Lines (with the total), Expected work orders (hidden when work orders are off), Documents.
 * Buttons by status (quoteButtons): Delete draft, Change, Approve to send (approve_quotes), Record
 * answer, Make job, Copy to new quote, Print. A yellow box shows its good-until warning. Only with
 * `quotes`: anyone else is told so (the database shows them nothing).
 */
export function QuotePage({ kind }: { kind: "quote" | "change_order" }) {
  const { quoteId = "", changeOrderId = "" } = useParams();
  const id = kind === "quote" ? quoteId : changeOrderId;
  const canQuote = useCanQuote();
  const load = useCallback(async (): Promise<Data | null> => {
    const ref: ParentRef = { kind, id };
    const [quote, co] = kind === "quote" ? [await loadQuote(id), null] : [null, await loadChangeOrder(id)];
    if (!quote && !co) return null;
    const [parts, names, today, jobNumber] = await Promise.all([loadParts(ref), loadNames(), shopToday(), co ? loadJobNumber(co.job_id) : null]);
    return { ref, quote, co, jobNumber, ...parts, names, today };
  }, [kind, id]);
  const title = kind === "quote" ? "Quote" : "Change order";
  const { state, reload } = useLoad(load, kind === "quote" ? "QUOTE-PAGE" : "CHANGE-ORDER-PAGE", title, canQuote ? `We couldn't find that ${title.toLowerCase()}.` : QUOTE_MESSAGES.noQuotes);
  if (!canQuote) {
    return (
      <FormPage title={title} testId="screen-quote">
        <Note>{QUOTE_MESSAGES.noQuotes}</Note>
      </FormPage>
    );
  }
  if (state.status !== "ready") return <NotReady title={title} testId="screen-quote" state={state} reload={() => void reload()} />;
  return <QuoteView data={state.data} reload={() => void reload()} />;
}

function QuoteView({ data, reload }: { data: Data; reload: () => void }) {
  const { ref, quote, co, jobNumber, lines, planned, docs, names, today } = data;
  const isCo = ref.kind === "change_order";
  const navigate = useNavigate();
  const business = useBusiness();
  const canQuote = useCanQuote();
  const canApprove = useCanApproveQuotes();
  const workOrdersOn = useWorkOrdersOn();
  const [asking, setAsking] = useState<Asking>(null);
  const [answer, setAnswer] = useState({ accepted: "", by: "", on: today, how: "" });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);

  const row = (quote ?? co) as QuoteView | ChangeOrderView;
  const status = row.status;
  const draft = status === "draft";
  const label = row.label;
  const pageTitle = row.title ? `${label}: ${row.title}` : label;
  const money = (c: number) => dollars(c, row.currency);
  const style = quote?.style ?? "full";
  const buttons = quoteButtons({ status, job_id: quote?.job_id ?? null }, { canQuote, canApprove }, isCo);

  const ask = (what: Asking) => {
    setError(null);
    setAsking(what);
  };

  // One runner for every asked action; a refusal stays in the dialog with the database's words.
  const run = async (code: string, call: () => PromiseLike<{ data?: unknown; error: { message: string; code?: string } | null }>, after: (data: unknown) => void) => {
    if (busy) return;
    setBusy(true);
    setError(null);
    try {
      const r = await call();
      if (r.error) {
        setError(saveError(r.error, isCo ? "change order" : "quote", code, pageTitle, business));
        return;
      }
      setAsking(null);
      after(r.data);
    } catch {
      setError(networkError(code, pageTitle, business));
    } finally {
      setBusy(false);
    }
  };

  const approve = () =>
    void run("QUOTE-APPROVE", () => (isCo ? db().rpc("money_approve_change_order", { change_order_id: ref.id }) : db().rpc("money_approve_quote", { quote_id: ref.id })), reload);
  const record = () =>
    void run(
      "QUOTE-ANSWER",
      () => {
        const args = { accepted: answer.accepted === "" ? null : answer.accepted === "yes", by_name: answer.by, answered_on: answer.on || null, how: answer.how || null };
        return isCo
          ? db().rpc("money_record_change_order_answer", { change_order_id: ref.id, ...args })
          : db().rpc("money_record_quote_answer", { quote_id: ref.id, ...args });
      },
      reload,
    );
  const makeJob = () => void run("QUOTE-MAKE-JOB", () => db().rpc("money_make_job", { quote_id: ref.id }), (jobId) => void navigate(paths.job(String(jobId))));
  const copy = () => void run("QUOTE-COPY", () => db().rpc("money_copy_quote", { quote_id: ref.id }), (newId) => void navigate(paths.quote(String(newId))));
  const deleteDraft = () =>
    void run(
      "QUOTE-DELETE",
      () => db().from(isCo ? "money_change_orders" : "money_quotes").delete().eq("id", ref.id),
      () => void navigate(isCo && co ? paths.job(co.job_id) : paths.quotes),
    );
  const removeLine = (l: QuoteLineRow) => void run("QUOTE-LINE-REMOVE", () => db().from("money_quote_lines").delete().eq("id", l.id), reload);
  const removePlanned = (p: PlannedRow) => void run("QUOTE-WORK-ORDER-REMOVE", () => db().from("money_planned_work_orders").delete().eq("id", p.id), reload);

  const upload = async (e: ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = "";
    if (!file || busy) return;
    setBusy(true);
    setError(null);
    try {
      await addQuoteDocument(ref, file);
      reload();
    } catch (x) {
      const m = x as { message: string; code?: string };
      setError(saveError(m, "document", "QUOTE-DOCUMENT-ADD", pageTitle, business));
    } finally {
      setBusy(false);
    }
  };
  const openDoc = async (d: QuoteDocRow) => {
    const url = await quoteDocumentLink(d.storage_path);
    if (url) window.open(url, "_blank", "noopener");
  };

  const actions = (
    <>
      {buttons.includes("delete") ? (
        <Button variant="neutral" onClick={() => ask("delete")}>
          Delete draft
        </Button>
      ) : null}
      {draft && canQuote ? (
        <Button variant="neutral" onClick={() => void navigate(paths.parentEdit(ref))}>
          Change
        </Button>
      ) : null}
      {buttons.includes("print") ? (
        <Button variant="neutral" onClick={() => void navigate(paths.parentPrint(ref))}>
          Print
        </Button>
      ) : null}
      {buttons.includes("copy") ? (
        <Button variant="neutral" onClick={copy} disabled={busy}>
          Copy to new quote
        </Button>
      ) : null}
      {buttons.includes("approve") ? (
        <Button variant="main" onClick={() => ask("approve")}>
          Approve to send
        </Button>
      ) : null}
      {buttons.includes("answer") ? (
        <Button variant="main" onClick={() => ask("answer")}>
          Record answer
        </Button>
      ) : null}
      {buttons.includes("make_job") ? (
        <Button variant="main" onClick={() => ask("make_job")}>
          Make job
        </Button>
      ) : null}
    </>
  );

  const right = "text-right tabular-nums";
  const canAddLines = draft && canQuote && (isCo || style !== "one_line");
  const linesTab = (
    <div className="flex flex-col gap-4">
      {canAddLines ? (
        <div>
          <Button variant="neutral" data-testid="quote-add-line" onClick={() => void navigate(paths.parentLine(ref))}>
            Add line
          </Button>
        </div>
      ) : null}
      {lines.length === 0 ? (
        <Note testId="quote-lines-empty">{style === "time_and_materials" && !isCo ? "Billed by the hour. Lines are optional." : "No lines yet."}</Note>
      ) : (
        <ListTable head={["Line", "Qty", "Unit price ($)", "Amount ($)", ...(canAddLines ? [""] : [])]}>
          {lines.map((l) => (
            <tr key={l.id} data-testid="quote-line">
              <ListCell>
                {l.description}
                <span className="block text-note text-text-muted">
                  {[QUOTE_LINE_KINDS[l.kind as keyof typeof QUOTE_LINE_KINDS] ?? l.kind, l.vendor_id ? names[l.vendor_id] : ""].filter(Boolean).join(" · ")}
                </span>
              </ListCell>
              <ListCell className={right}>{qtyWords(Number(l.qty))}</ListCell>
              <ListCell className={right}>{money(l.unit_price_cents)}</ListCell>
              <ListCell className={right}>{money(l.amount_cents)}</ListCell>
              {canAddLines ? (
                <ListCell>
                  <span className="flex flex-wrap justify-end gap-2">
                    <Button variant="neutral" onClick={() => void navigate(paths.parentLine(ref, l.id))}>
                      Change
                    </Button>
                    <Button variant="neutral" onClick={() => ask({ removeLine: l })}>
                      Remove
                    </Button>
                  </span>
                </ListCell>
              ) : null}
            </tr>
          ))}
          <tr data-testid="quote-total">
            <ListCell className="font-medium">Total</ListCell>
            <ListCell />
            <ListCell />
            <ListCell className={`${right} font-medium`}>{money(row.total_cents)}</ListCell>
            {canAddLines ? <ListCell /> : null}
          </tr>
        </ListTable>
      )}
    </div>
  );

  const plannedTab = (
    <div className="flex flex-col gap-4">
      {draft && canQuote ? (
        <div>
          <Button variant="neutral" data-testid="quote-add-work-order" onClick={() => void navigate(paths.parentPlanned(ref))}>
            Add expected work order
          </Button>
        </div>
      ) : null}
      {planned.length === 0 ? (
        <Note testId="quote-work-orders-empty">
          {isCo ? "No expected work orders. Accepting it adds none to the job." : "No expected work orders. The job gets work order 1, titled after the quote."}
        </Note>
      ) : (
        <ListTable head={["#", "Work order", "Kind", "Vendor", ...(draft && canQuote ? [""] : [])]}>
          {planned.map((p, i) => (
            <tr key={p.id} data-testid="quote-work-order">
              <ListCell>{i + 1}</ListCell>
              <ListCell>{p.title}</ListCell>
              <ListCell>{PLANNED_KINDS[p.kind as keyof typeof PLANNED_KINDS] ?? p.kind}</ListCell>
              <ListCell>{p.vendor_id ? (names[p.vendor_id] ?? "") : ""}</ListCell>
              {draft && canQuote ? (
                <ListCell>
                  <span className="flex flex-wrap justify-end gap-2">
                    <Button variant="neutral" onClick={() => void navigate(paths.parentPlanned(ref, p.id))}>
                      Change
                    </Button>
                    <Button variant="neutral" onClick={() => ask({ removePlanned: p })}>
                      Remove
                    </Button>
                  </span>
                </ListCell>
              ) : null}
            </tr>
          ))}
        </ListTable>
      )}
    </div>
  );

  const docsTab = (
    <div className="flex flex-col gap-4">
      {canQuote ? (
        <label className="flex flex-col gap-2 text-body text-text">
          <span>Add a document (PDF, JPG or PNG, up to 20 MB)</span>
          <input data-testid="quote-document-input" type="file" accept="application/pdf,image/jpeg,image/png" onChange={(e) => void upload(e)} disabled={busy} />
        </label>
      ) : null}
      {docs.length === 0 ? (
        <Note testId="quote-documents-empty">No documents yet.</Note>
      ) : (
        <ListTable head={["Document", "Added"]}>
          {docs.map((d) => (
            <tr key={d.id} data-testid="quote-document">
              <ListCell>
                <button type="button" className="text-text underline underline-offset-4" onClick={() => void openDoc(d)}>
                  {d.file_name}
                </button>
              </ListCell>
              <ListCell>{dateWords(d.uploaded_at.slice(0, 10))}</ListCell>
            </tr>
          ))}
        </ListTable>
      )}
    </div>
  );

  const answered = row.answered_on
    ? `${status === "accepted" ? "Accepted" : "Declined"} by ${row.answer_by_name ?? ""}, ${dateWords(row.answered_on)} (${ANSWER_HOW[row.answer_how as keyof typeof ANSWER_HOW] ?? row.answer_how ?? ""})`
    : "Not yet";

  const facts = isCo
    ? [
        { label: "Job", value: co ? <Link to={paths.job(co.job_id)} className="text-text underline underline-offset-4">{jobLinkWords(jobNumber)}</Link> : "—" },
        { label: "Reason", value: dash(co?.reason) },
        { label: "Total", value: <span data-testid="quote-total-fact">{money(row.total_cents)}</span> },
        { label: "Good until", value: row.good_until ? dateWords(row.good_until) : "—" },
        { label: "Customer's answer", value: answered },
      ]
    : [
        {
          label: "Customer",
          value: (
            <span className="flex flex-col" data-testid="quote-customer">
              <span>{dash(quote?.customer_name)}</span>
              {quote?.site_id ? <span className="text-text-muted">{names[quote.site_id] ?? ""}</span> : null}
            </span>
          ),
        },
        { label: "Machine", value: quote?.equipment_id ? (names[quote.equipment_id] ?? "—") : "—" },
        { label: "Job type", value: quote?.job_type_id ? (names[quote.job_type_id] ?? "—") : "—" },
        { label: "Style", value: STYLE_WORDS[style as keyof typeof STYLE_WORDS] ?? style },
        ...(style === "time_and_materials"
          ? [
              { label: "Hourly rate", value: quote?.hourly_rate_cents != null ? `${money(quote.hourly_rate_cents)} an hour` : "—" },
              { label: "Rough estimate", value: quote?.estimate_cents != null ? money(quote.estimate_cents) : "—" },
            ]
          : []),
        { label: "Total", value: <span data-testid="quote-total-fact">{quote ? quoteTotalWords(quote) : money(row.total_cents)}</span> },
        { label: "Good until", value: row.good_until ? dateWords(row.good_until) : "—" },
        { label: "Customer's answer", value: answered },
        {
          label: "Job",
          value: quote?.job_id ? (
            <Link to={paths.job(quote.job_id)} className="text-text underline underline-offset-4">
              Job {quote.job_number}
            </Link>
          ) : (
            "Not yet"
          ),
        },
        ...(quote?.notes ? [{ label: "Notes", value: quote.notes }] : []),
      ];

  const badge = QUOTE_STATUS_BADGE[status] ?? { label: status, tone: "neutral" as const };
  const tabs = [
    { id: "lines", label: "Lines", content: linesTab },
    ...(workOrdersOn === false ? [] : [{ id: "work-orders", label: "Expected work orders", content: plannedTab }]),
    { id: "documents", label: "Documents", content: docsTab },
  ];

  return (
    <>
      <WarningBox warnings={row.warning ? [row.warning] : []} testId="quote-warning" />
      {error && !asking ? <ErrorBox error={error} /> : null}
      {/* A long word in the title wraps instead of widening the page. */}
      <div className="[&_h1]:wrap-anywhere">
        <DetailPage title={pageTitle} badge={<StatusBadge tone={badge.tone} label={badge.label} testId="quote-status" />} testId="screen-quote" actions={actions} facts={facts} tabs={tabs} />
      </div>
      {asking === "approve" ? (
        <ConfirmDialog
          title={approveTitle(label, { style, total_cents: row.total_cents, estimate_cents: quote?.estimate_cents ?? null, currency: row.currency })}
          message={<span>{approveMessage(isCo)}</span>}
          confirmLabel="Approve to send"
          busyLabel="Approving…"
          busy={busy}
          onConfirm={approve}
          onCancel={() => setAsking(null)}
        >
          {error ? <ErrorBox error={error} /> : null}
        </ConfirmDialog>
      ) : null}
      {asking === "delete" ? (
        <ConfirmDialog
          title={`Delete draft ${label}?`}
          message={<span>Its lines and expected work orders go with it.</span>}
          confirmLabel="Delete draft"
          cancelLabel="Keep draft"
          busyLabel="Deleting…"
          busy={busy}
          onConfirm={deleteDraft}
          onCancel={() => setAsking(null)}
        >
          {error ? <ErrorBox error={error} /> : null}
        </ConfirmDialog>
      ) : null}
      {asking === "make_job" ? (
        <ConfirmDialog
          title={`Make a job from ${label}?`}
          message={<span>{makeJobMessage(workOrdersOn === false ? 0 : planned.length, lines.filter((l) => l.kind === "permit").length)}</span>}
          confirmLabel="Make job"
          busyLabel="Making the job…"
          busy={busy}
          onConfirm={makeJob}
          onCancel={() => setAsking(null)}
        >
          {error ? <ErrorBox error={error} /> : null}
        </ConfirmDialog>
      ) : null}
      {asking === "answer" ? (
        <ConfirmDialog
          title={`Record the customer's answer to ${label}`}
          message={
            <div className="flex flex-col gap-4">
              <SelectField
                id="answer-accepted"
                label="Answer"
                placeholder="Choose accepted or declined"
                options={[
                  { value: "yes", label: "Accepted" },
                  { value: "no", label: "Declined" },
                ]}
                value={answer.accepted}
                onChange={(e) => setAnswer((a) => ({ ...a, accepted: e.target.value }))}
              />
              <Field id="answer-by" label="Who answered" required value={answer.by} onChange={(e) => setAnswer((a) => ({ ...a, by: e.target.value }))} />
              <Field id="answer-on" label="When" type="date" required value={answer.on} onChange={(e) => setAnswer((a) => ({ ...a, on: e.target.value }))} />
              <SelectField
                id="answer-how"
                label="How"
                placeholder="Choose how they answered"
                options={Object.entries(ANSWER_HOW).map(([value, l]) => ({ value, label: l }))}
                value={answer.how}
                onChange={(e) => setAnswer((a) => ({ ...a, how: e.target.value }))}
              />
            </div>
          }
          confirmLabel="Save answer"
          busyLabel="Saving…"
          busy={busy}
          onConfirm={record}
          onCancel={() => setAsking(null)}
        >
          {error ? <ErrorBox error={error} /> : null}
        </ConfirmDialog>
      ) : null}
      {asking && typeof asking === "object" && "removeLine" in asking ? (
        <ConfirmDialog
          title={`Remove the line "${asking.removeLine.description}"?`}
          message={<span>The total is worked out again.</span>}
          confirmLabel="Remove"
          cancelLabel="Keep line"
          busyLabel="Removing…"
          busy={busy}
          onConfirm={() => removeLine(asking.removeLine)}
          onCancel={() => setAsking(null)}
        >
          {error ? <ErrorBox error={error} /> : null}
        </ConfirmDialog>
      ) : null}
      {asking && typeof asking === "object" && "removePlanned" in asking ? (
        <ConfirmDialog
          title={`Remove the expected work order "${asking.removePlanned.title}"?`}
          message={<span>Lines tied to it stay, without it.</span>}
          confirmLabel="Remove"
          cancelLabel="Keep it"
          busyLabel="Removing…"
          busy={busy}
          onConfirm={() => removePlanned(asking.removePlanned)}
          onCancel={() => setAsking(null)}
        >
          {error ? <ErrorBox error={error} /> : null}
        </ConfirmDialog>
      ) : null}
    </>
  );
}
