import { useCallback, useEffect, useState } from "react";
import { useNavigate, useParams } from "react-router";
import { CheckboxField, SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import {
  ASSIGNMENT_COLUMNS,
  ASSIGNMENT_VIEW,
  db,
  must,
  saveError,
  shopToday,
  useAskBeforeLeaving,
  useLoad,
  useMe,
  workOrderOneWarnings,
  type AssignmentRow,
  type PersonOption,
} from "./data";
import { schedulingPaths } from "./paths";
import { checkSchedule, everyoneLabel, MESSAGES, minutesToWords, outSentence, personLabel, problemList, readHoursMinutes, type ScheduleFields } from "./rules";

type Job = { id: string; number: number; status: string; job_type_id: string; job_type_name: string };
type Data = { job: Job; usual: number | null; current: AssignmentRow | null; today: string };

/**
 * Schedule a job (SPEC "Screens": Form, opened from jobs' Job page). Person: only the people who
 * can do this job on the chosen day (scheduling_who_can_do, through scheduling_people_for_job);
 * "Show everyone" lists the rest too, each with the reason they can't, if this viewer may know it (an
 * admin, or the certifications permission; Derek 2026-12-24). Day (today or later, the
 * shop's date), start time (optional), expected time (optional; shows the job type's usual time,
 * never saved as a guess). Save runs the full check in the database (scheduling_assign) and shows
 * any refusal, word for word, in the error box. An assigned job opens with its assignment: saving
 * moves it. A certification problem doesn't refuse (slice 5.2): the save goes through, and the
 * warnings ("Warning: ...", the database's words) show in a yellow box with "Back to job".
 */
export function ScheduleForm() {
  const { jobId = "" } = useParams();
  const me = useMe();
  const title = "Schedule job";
  const testId = "screen-schedule-form";

  const load = useCallback(async (): Promise<Data | null> => {
    const client = db();
    const [j, a, today] = await Promise.all([
      client.from("jobs_job_v1").select("id, number, status, job_type_id, job_type_name").eq("id", jobId).maybeSingle(),
      client.from(ASSIGNMENT_VIEW).select(ASSIGNMENT_COLUMNS).eq("job_id", jobId).maybeSingle(),
      shopToday(),
    ]);
    const job = must(j) as Job | null;
    if (!job) return null;
    const t = must(await client.from("jobs_job_type_v1").select("usual_labour_minutes").eq("id", job.job_type_id).maybeSingle()) as {
      usual_labour_minutes: number | null;
    } | null;
    return { job, usual: t?.usual_labour_minutes ?? null, current: must(a) as AssignmentRow | null, today };
  }, [jobId]);
  const { state, reload } = useLoad(load, "SCHEDULE-FORM", title, "We couldn't find that job.");

  if (!me.canChange) {
    return (
      <FormPage title={title} testId={testId}>
        <FormMessage>{me.switchedOff ? MESSAGES.switchedOff : `${MESSAGES.changers} Ask your admin.`}</FormMessage>
      </FormPage>
    );
  }
  if (state.status === "failed") {
    return (
      <FormPage title={title} testId={testId} actions={<Button onClick={() => void reload()}>Try again</Button>}>
        <ErrorBox error={state.error} />
      </FormPage>
    );
  }
  if (state.status !== "ready") {
    return (
      <FormPage title={title} testId={testId}>
        <FormMessage>Loading…</FormMessage>
      </FormPage>
    );
  }
  return <ScheduleFormView key={jobId} testId={testId} data={state.data} business={me.business} />;
}

function ScheduleFormView({ testId, data, business }: { testId: string; data: Data; business: string | null }) {
  const { job, usual, current, today } = data;
  const navigate = useNavigate();
  const title = current ? `Move job ${job.number}` : `Schedule job ${job.number}`;
  const initial: ScheduleFields = {
    userId: current?.user_id ?? "",
    workOn: current?.work_on ?? today,
    startTime: current?.start_time?.slice(0, 5) ?? "",
    hours: current?.expected_minutes != null ? String(Math.floor(current.expected_minutes / 60)) : "",
    minutes: current?.expected_minutes != null ? String(current.expected_minutes % 60) : "",
  };
  const [form, setForm] = useState<ScheduleFields>(initial);
  const [touched, setTouched] = useState<Partial<Record<string, boolean>>>({});
  const [everyone, setEveryone] = useState(false);
  const [people, setPeople] = useState<PersonOption[] | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const [warnings, setWarnings] = useState<string[] | null>(null);
  const problems = checkSchedule(form, today);
  const dirty = (Object.keys(form) as (keyof ScheduleFields)[]).some((k) => form[k] !== initial[k]);
  useAskBeforeLeaving(dirty);

  // The person list depends on the day: who holds every certification on that day.
  useEffect(() => {
    let live = true;
    setPeople(null);
    if (!form.workOn) return;
    void (async () => {
      try {
        const r = await db().rpc("scheduling_people_for_job", { job_id: job.id, on_day: form.workOn });
        if (live) setPeople((must(r) ?? []) as PersonOption[]);
      } catch {
        if (live) setError(makeError(CANT_REACH_MESSAGE, "SCHEDULE-PEOPLE-LOAD", title, business));
      }
    })();
    return () => {
      live = false;
    };
  }, [job.id, form.workOn, title, business]);

  if (job.status === "done" || job.status === "cancelled") {
    return (
      <FormPage title={title} testId={testId} actions={<Button onClick={() => void navigate(schedulingPaths.job(job.id))}>Back to job {job.number}</Button>}>
        <FormMessage>{job.status === "done" ? MESSAGES.jobDone : MESSAGES.jobCancelled}</FormMessage>
      </FormPage>
    );
  }
  // Out on a tablet (Phase 2): the schedule is frozen until the office recalls it on the Job page.
  // The database refuses a save with the same words; the name is whoever took it out.
  if (job.status === "checked_out") {
    return (
      <FormPage title={title} testId={testId} actions={<Button onClick={() => void navigate(schedulingPaths.job(job.id))}>Back to job {job.number}</Button>}>
        <ErrorBox error={makeError(outSentence(current?.checked_out_by_name ?? current?.person_name ?? "the assigned person"), "SCHEDULE-OUT", title, business)} />
      </FormPage>
    );
  }

  const set = (k: keyof ScheduleFields, v: string) => setForm((f) => ({ ...f, [k]: v }));
  const touch = (k: string) => () => setTouched((t) => ({ ...t, [k]: true }));
  const shown = (people ?? []).filter((p) => everyone || p.can_do || p.user_id === form.userId);
  const options = shown.map((p) => ({ value: p.user_id, label: personLabel(p) }));
  const nobody = people !== null && !people.some((p) => p.can_do);

  const submit = async () => {
    if (busy) return;
    setError(null);
    setTouched({ userId: true, workOn: true, expected: true });
    const list = problemList(problems);
    if (list.length) {
      setError(makeError(`Fix these, then save again: ${list.join(" ")}`, "SCHEDULE-SAVE-CHECK", title, business));
      return;
    }
    setBusy(true);
    try {
      const r = await db().rpc("scheduling_assign", {
        job_id: job.id,
        user_id: form.userId,
        work_on: form.workOn,
        start_time: form.startTime || null,
        expected_minutes: readHoursMinutes(form.hours, form.minutes).minutes,
      });
      if (r.error) {
        setError(saveError(r.error, "schedule", "SCHEDULE-SAVE", title, business));
        return;
      }
      // Saved. Warnings (a certification nobody on it holds that day) show here, never a refusal.
      const w = await workOrderOneWarnings(job.id);
      if (w.length) {
        setWarnings(w);
        return;
      }
      void navigate(schedulingPaths.job(job.id));
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, "SCHEDULE-SAVE-NETWORK", title, business));
    } finally {
      setBusy(false);
    }
  };

  if (warnings) {
    return (
      <FormPage
        title={title}
        testId={testId}
        actions={<Button onClick={() => void navigate(schedulingPaths.job(job.id))}>Back to job {job.number}</Button>}
      >
        <div data-testid="schedule-warnings" role="status" className="rounded-control bg-warning-bg p-4 text-body text-warning-text">
          <p className="m-0 font-semibold">Saved.</p>
          {warnings.map((w) => (
            <p key={w} className="m-0">
              {w}
            </p>
          ))}
        </div>
      </FormPage>
    );
  }

  return (
    <FormPage
      title={title}
      testId={testId}
      onSubmit={() => void submit()}
      actions={
        <>
          <Button variant="neutral" onClick={() => void navigate(schedulingPaths.job(job.id))} disabled={busy}>
            Cancel
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
            {busy ? "Saving…" : "Save schedule"}
          </Button>
        </>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      <Field
        id="schedule-day"
        label="Day"
        type="date"
        min={today}
        value={form.workOn}
        error={touched.workOn ? (problems.workOn ?? null) : null}
        onBlur={touch("workOn")}
        onChange={(e) => set("workOn", e.target.value)}
      />
      <SelectField
        id="schedule-person"
        label="Person"
        placeholder={people === null ? "Loading…" : nobody && !everyone ? "Nobody can do this job that day" : "Choose a person"}
        hint={`${job.job_type_name}: only people certified on that day are listed.`}
        options={options}
        value={form.userId}
        error={touched.userId ? (problems.userId ?? null) : null}
        onBlur={touch("userId")}
        onChange={(e) => set("userId", e.target.value)}
      />
      <CheckboxField id="schedule-everyone" label={everyoneLabel(people ?? [])} checked={everyone} onChange={(e) => setEveryone(e.target.checked)} />
      <Field id="schedule-start" label="Start time (optional)" type="time" value={form.startTime} onChange={(e) => set("startTime", e.target.value)} />
      <div className="flex flex-wrap gap-4">
        <Field
          id="schedule-hours"
          label="Expected time (optional): hours"
          inputMode="numeric"
          value={form.hours}
          hint={usual != null ? `Usual time: ${minutesToWords(usual)}` : undefined}
          error={touched.expected ? (problems.expected ?? null) : null}
          onBlur={touch("expected")}
          onChange={(e) => set("hours", e.target.value)}
        />
        <Field id="schedule-minutes" label="Minutes" inputMode="numeric" value={form.minutes} onBlur={touch("expected")} onChange={(e) => set("minutes", e.target.value)} />
      </div>
    </FormPage>
  );
}
