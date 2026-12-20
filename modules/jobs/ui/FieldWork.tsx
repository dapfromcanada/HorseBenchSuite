import { useEffect, useState, type ReactNode } from "react";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field } from "@/components/app/FormPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { dateWords, db, photoLink, saveError, useBusiness, type CheckinRow, type FieldItem } from "./data";
import { Note, WarningBox } from "./parts";
import { minutesToWords, todayIn } from "./rules";

/**
 * The Job page's Field work tab (SPEC Phase 2 "Screens (office)"): the time, notes and photos sent
 * from the tablet. Work from an applied check-in counts on the job. Work from a check-in that needs
 * review is shown apart, under its red "Needs review" badge and the reasons, and doesn't count until
 * the office marks it Reviewed (jobs_review_field_work, with an optional note). Reviewing never
 * changes the job's status: the office finishes the job the normal way.
 */
export function FieldWorkTab({
  checkins,
  items,
  timeZone,
  canChange,
  title,
  reload,
}: {
  checkins: CheckinRow[];
  items: FieldItem[];
  timeZone: string;
  canChange: boolean;
  title: string;
  reload: () => void;
}) {
  const [reviewing, setReviewing] = useState<CheckinRow | null>(null);
  const review = checkins.filter((c) => c.outcome === "needs_review");
  const applied = items.filter((i) => !i.needs_review);
  const day = (ts: string | null) => (ts ? dateWords(todayIn(timeZone, new Date(ts))) : "");

  if (items.length === 0 && review.length === 0) return <Note testId="field-work-empty">No field work yet.</Note>;
  return (
    <div className="flex flex-col gap-6" data-testid="field-work">
      {review.map((c) => (
        <section key={c.id} data-testid="field-work-review" className="flex flex-col gap-3 rounded-card border border-border p-4">
          <div className="flex flex-wrap items-center justify-between gap-3">
            {c.reviewed_at ? <StatusBadge tone="neutral" label="Reviewed" /> : <StatusBadge tone="danger" label="Needs review" />}
            {canChange && !c.reviewed_at ? (
              <Button variant="neutral" onClick={() => setReviewing(c)}>
                Reviewed
              </Button>
            ) : null}
          </div>
          <ul className="m-0 flex flex-col gap-1 pl-6 text-body text-text" data-testid="field-work-problems">
            {c.problems.map((p) => (
              <li key={p}>{p}</li>
            ))}
          </ul>
          <WarningBox warnings={c.warnings ?? []} testId="field-work-warnings" />
          {c.reviewed_at ? (
            <Note testId="field-work-reviewed">
              Reviewed on {day(c.reviewed_at)}.{c.review_note ? ` Note: ${c.review_note}` : ""}
            </Note>
          ) : null}
          <Items items={items.filter((i) => i.checkin_id === c.id)} day={day} />
        </section>
      ))}
      <Items items={applied} day={day} />
      {reviewing ? <ReviewDialog checkin={reviewing} title={title} onDone={() => { setReviewing(null); reload(); }} onCancel={() => setReviewing(null)} /> : null}
    </div>
  );
}

function Items({ items, day }: { items: FieldItem[]; day: (ts: string | null) => string }) {
  const time = items.filter((i) => i.kind === "time").sort((a, b) => (a.work_on ?? "").localeCompare(b.work_on ?? ""));
  const notes = items.filter((i) => i.kind === "note").sort((a, b) => (a.at ?? "").localeCompare(b.at ?? ""));
  const photos = items.filter((i) => i.kind === "photo").sort((a, b) => (a.at ?? "").localeCompare(b.at ?? ""));
  return (
    <>
      {time.length ? (
        <Section title="Time">
          {time.map((t) => (
            <li key={t.item_id} data-testid="field-time">
              {minutesToWords(t.minutes)} on {dateWords(t.work_on)}
            </li>
          ))}
        </Section>
      ) : null}
      {notes.length ? (
        <Section title="Notes">
          {notes.map((n) => (
            <li key={n.item_id} data-testid="field-note" className="whitespace-pre-wrap wrap-anywhere">
              {n.body}
              {n.at ? <span className="text-text-muted"> ({day(n.at)})</span> : null}
            </li>
          ))}
        </Section>
      ) : null}
      {photos.length ? (
        <Section title="Photos">
          {photos.map((p) => (
            <li key={p.item_id} data-testid="field-photo" className="list-none">
              <Photo path={p.storage_path ?? ""} caption={p.caption} />
            </li>
          ))}
        </Section>
      ) : null}
    </>
  );
}

function Section({ title, children }: { title: string; children: ReactNode }) {
  return (
    <div className="flex flex-col gap-2">
      <h2 className="m-0 text-body font-semibold text-text">{title}</h2>
      <ul className="m-0 flex flex-col gap-2 pl-6 text-body text-text">{children}</ul>
    </div>
  );
}

function Photo({ path, caption }: { path: string; caption: string | null }) {
  const [url, setUrl] = useState<string | null | undefined>(undefined);
  useEffect(() => {
    let live = true;
    photoLink(path)
      .then((u) => live && setUrl(u))
      .catch(() => live && setUrl(null));
    return () => {
      live = false;
    };
  }, [path]);
  return (
    <figure className="m-0 flex flex-col gap-1">
      {url ? (
        <img src={url} alt={caption ?? "Photo"} className="w-menu max-w-full rounded-card border border-border" />
      ) : (
        <Note>{url === null ? "We couldn't load this photo." : "Loading…"}</Note>
      )}
      {caption ? <figcaption className="text-note text-text-muted">{caption}</figcaption> : null}
    </figure>
  );
}

function ReviewDialog({ checkin, title, onDone, onCancel }: { checkin: CheckinRow; title: string; onDone: () => void; onCancel: () => void }) {
  const business = useBusiness();
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const save = async () => {
    if (busy) return;
    setBusy(true);
    setError(null);
    try {
      const { error: e } = await db().rpc("jobs_review_field_work", { checkin_id: checkin.id, note: note.trim() || null });
      if (e) {
        setError(saveError(e, "review", "JOB-REVIEW", title, business));
        return;
      }
      onDone();
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, "JOB-REVIEW-NETWORK", title, business));
    } finally {
      setBusy(false);
    }
  };
  return (
    <ConfirmDialog
      title="Mark this field work reviewed?"
      message={
        <div className="flex flex-col gap-4">
          <span>The job doesn't change. To finish it, use Mark done.</span>
          <Field id="review-note" label="Note (optional)" value={note} onChange={(e) => setNote(e.target.value)} />
        </div>
      }
      confirmLabel="Reviewed"
      cancelLabel="Cancel"
      busyLabel="Saving…"
      busy={busy}
      onConfirm={() => void save()}
      onCancel={onCancel}
    >
      {error ? <ErrorBox error={error} /> : null}
    </ConfirmDialog>
  );
}
