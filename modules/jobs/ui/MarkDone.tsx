import { useCallback, useState } from "react";
import { useNavigate, useParams } from "react-router";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import {
  dateWords,
  db,
  JOB_COLUMNS,
  loadAssignments,
  loadCheckouts,
  loadShopToday,
  must,
  saveError,
  useAskBeforeLeaving,
  useBusiness,
  useCanChange,
  useLoad,
  useMyId,
  type AssignmentView,
  type JobRow,
} from "./data";
import { Note, NotReady } from "./parts";
import { paths } from "./paths";
import { checkMarkDone, finalWords, MESSAGES, outMessage } from "./rules";

type Data = { job: JobRow; assignment: AssignmentView | null; today: string; outWith: string | null };

/**
 * Mark done (SPEC "Screens": Form), from the Job page of a scheduled job. Done date (the shop's
 * today by default, shown), time worked in hours and minutes, note. Save calls jobs_mark_done,
 * which runs scheduling's certification check for the assigned person on the done date: any
 * problem comes back as one message naming each certification and date, shown in the error box,
 * and nothing is saved. An admin or office person, or the person assigned, may mark it done.
 * A job out on a tablet shows "This job is out on <tech>'s tablet. Recall it first." instead (X9).
 */
export function MarkDone() {
  const { jobId = "" } = useParams();
  const load = useCallback(async (): Promise<Data | null> => {
    const [j, assignments, today, checkouts] = await Promise.all([
      db().from("jobs").select(JOB_COLUMNS).eq("id", jobId).maybeSingle(),
      loadAssignments([jobId]),
      loadShopToday(),
      loadCheckouts([jobId]),
    ]);
    const job = must(j) as JobRow | null;
    return job ? { job, assignment: assignments?.get(job.id) ?? null, today, outWith: checkouts?.get(job.id)?.person_name ?? null } : null;
  }, [jobId]);
  const { state, reload } = useLoad(load, "MARK-DONE", "Mark done", "We couldn't find that job.");
  if (state.status !== "ready") return <NotReady title="Mark done" testId="screen-mark-done" state={state} reload={() => void reload()} />;
  return <MarkDoneView data={state.data} />;
}

function MarkDoneView({ data }: { data: Data }) {
  const { job, assignment, today } = data;
  const navigate = useNavigate();
  const business = useBusiness();
  const canChange = useCanChange();
  const myId = useMyId();
  const title = `Mark job ${job.number} done`;
  const testId = "screen-mark-done";
  const [doneOn, setDoneOn] = useState(today);
  const [hours, setHours] = useState("");
  const [minutes, setMinutes] = useState("");
  const [note, setNote] = useState("");
  const [touched, setTouched] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const dirty = doneOn !== today || hours !== "" || minutes !== "" || note !== "";
  useAskBeforeLeaving(dirty && !busy);

  const back = (
    <Button onClick={() => void navigate(paths.job(job.id))} disabled={busy}>
      Back to job {job.number}
    </Button>
  );
  const final = finalWords(job.status);
  if (final) {
    return (
      <FormPage title={title} testId={testId} actions={back}>
        <FormMessage>{final}</FormMessage>
      </FormPage>
    );
  }
  if (job.status === "checked_out") {
    return (
      <FormPage title={title} testId={testId} actions={back}>
        <FormMessage>{outMessage(data.outWith)}</FormMessage>
      </FormPage>
    );
  }
  if (job.status !== "scheduled" || !assignment) {
    return (
      <FormPage title={title} testId={testId} actions={back}>
        <FormMessage>{MESSAGES.scheduleFirst}</FormMessage>
      </FormPage>
    );
  }
  if (!canChange && assignment.user_id !== myId) {
    return (
      <FormPage title={title} testId={testId} actions={back}>
        <FormMessage>{MESSAGES.whoMarksDone}</FormMessage>
      </FormPage>
    );
  }

  const check = checkMarkDone({ doneOn, hours, minutes }, today);
  const save = async () => {
    if (busy) return;
    setTouched(true);
    setError(null);
    const problems = [check.doneOn, check.time].filter((p): p is string => !!p);
    if (problems.length) {
      setError(makeError(`Fix these, then save again: ${problems.join(" ")}`, "MARK-DONE-CHECK", title, business));
      return;
    }
    setBusy(true);
    try {
      const { error: e } = await db().rpc("jobs_mark_done", {
        job_id: job.id,
        done_on: doneOn,
        labour_minutes: check.minutes,
        note: note.trim() || null,
      });
      if (e) {
        setError(saveError(e, "job", "MARK-DONE-SAVE", title, business));
        return;
      }
      void navigate(paths.job(job.id));
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, "MARK-DONE-NETWORK", title, business));
    } finally {
      setBusy(false);
    }
  };

  return (
    <FormPage
      title={title}
      testId={testId}
      onSubmit={() => void save()}
      actions={
        <>
          <Button variant="neutral" onClick={() => void navigate(paths.job(job.id))} disabled={busy}>
            Cancel
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
            {busy ? "Saving…" : "Mark done"}
          </Button>
        </>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      <Note testId="mark-done-assigned">
        Assigned to {assignment.person_name} for {dateWords(assignment.work_on)}. Their certifications are checked for the done date.
      </Note>
      <Field
        id="done-on"
        label="Done date"
        type="date"
        hint={doneOn === today ? `Today, ${dateWords(today)}.` : dateWords(doneOn)}
        max={today}
        value={doneOn}
        error={touched ? check.doneOn : null}
        onChange={(e) => setDoneOn(e.target.value)}
        onBlur={() => setTouched(true)}
      />
      <span className="flex flex-wrap gap-3">
        <Field
          id="done-hours"
          label="Time worked: hours"
          inputMode="numeric"
          value={hours}
          error={touched ? check.time : null}
          onChange={(e) => setHours(e.target.value)}
          onBlur={() => setTouched(true)}
        />
        <Field id="done-minutes" label="Minutes" inputMode="numeric" value={minutes} onChange={(e) => setMinutes(e.target.value)} onBlur={() => setTouched(true)} />
      </span>
      <Field id="done-note" label="Note (optional)" value={note} onChange={(e) => setNote(e.target.value)} />
    </FormPage>
  );
}
