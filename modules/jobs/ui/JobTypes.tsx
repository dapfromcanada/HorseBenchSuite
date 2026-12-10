import { useCallback, useEffect, useState } from "react";
import { useNavigate, useParams } from "react-router";
import { CheckboxField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { ListCard, ListCards, ListCell, ListPage, ListTable } from "@/components/app/ListPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { useSession } from "@/lib/session";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { db, loadNames, must, requiredWords, saveError, useAskBeforeLeaving, useBusiness, useCanChange, useLoad, type JobTypeRow, type Names } from "./data";
import { Note, NotReady } from "./parts";
import { paths } from "./paths";
import { checkJobTypeName, checkNextNumber, MESSAGES, minutesToWords, readHoursMinutes, splitMinutes } from "./rules";

const SCREEN = "Job types";

type Data = { names: Names; nextNumber: number | null; highest: number | null };

async function loadTypes(): Promise<Data> {
  const client = db();
  const [names, n, top] = await Promise.all([
    loadNames(),
    client.from("job_numbers").select("next_number").maybeSingle(),
    client.from("jobs").select("number").order("number", { ascending: false }).limit(1).maybeSingle(),
  ]);
  return {
    names,
    nextNumber: ((must(n) as { next_number: number } | null) ?? null)?.next_number ?? null,
    highest: ((must(top) as { number: number } | null) ?? null)?.number ?? null,
  };
}

/**
 * Job types (SPEC "Screens": List page). Name, certifications needed (from people's list), usual
 * time, archived or in use; Add job type, Edit, Archive / Bring back for an Admin or office person.
 * Also the "Jobs" setup step's screen (setup_steps.screen = /m/jobs/types): the first job number
 * is chosen here too, and changed here later. A tech sees the list read-only.
 */
export function JobTypes() {
  const canChange = useCanChange();
  const business = useBusiness();
  const { refreshSetup } = useSession();
  const navigate = useNavigate();
  const { state, reload } = useLoad(loadTypes, "TYPES-LIST", SCREEN, "We couldn't find your job types.");
  const [busy, setBusy] = useState<string | null>(null);
  const [error, setError] = useState<AppError | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [number, setNumber] = useState("");
  const [numberTouched, setNumberTouched] = useState(false);

  const ready = state.status === "ready" ? state.data : null;
  useEffect(() => {
    if (ready) setNumber(ready.nextNumber === null ? "" : String(ready.nextNumber));
  }, [ready]);

  const run = async (key: string, code: string, work: () => PromiseLike<{ error: { message: string; code?: string } | null }>) => {
    if (busy) return;
    setBusy(key);
    setError(null);
    setNotice(null);
    try {
      const { error: e } = await work();
      if (e) {
        setError(saveError(e, key === "number" ? "job number" : "job type", code, SCREEN, business));
        return;
      }
      await reload();
      await refreshSetup();
      setNotice("Saved.");
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, `${code}-NETWORK`, SCREEN, business));
    } finally {
      setBusy(null);
    }
  };

  if (!ready) return <NotReady title={SCREEN} testId="screen-job-types" state={state} reload={() => void reload()} />;

  const { names } = ready;
  const numberProblem = checkNextNumber(number, ready.highest);
  const saveNumber = () => {
    setNumberTouched(true);
    if (numberProblem) {
      setError(makeError(`Fix these, then save again: ${numberProblem}`, "TYPES-NUMBER-CHECK", SCREEN, business));
      return;
    }
    const value = Number(number.trim());
    void run("number", "TYPES-NUMBER", () =>
      ready.nextNumber === null
        ? db().from("job_numbers").insert({ next_number: value })
        : db().from("job_numbers").update({ next_number: value }).not("id", "is", null),
    );
  };
  const archiveButton = (t: JobTypeRow) =>
    canChange ? (
      <Button
        variant="neutral"
        disabled={busy !== null}
        onClick={() =>
          void run(t.id, "TYPES-ARCHIVE", () =>
            db()
              .from("job_types")
              .update({ archived_at: t.archived_at ? null : new Date().toISOString() })
              .eq("id", t.id),
          )
        }
      >
        {t.archived_at ? "Bring back" : "Archive"}
      </Button>
    ) : null;
  const editButton = (t: JobTypeRow) =>
    canChange ? (
      <Button variant="neutral" onClick={() => void navigate(paths.editType(t.id))}>
        Edit
      </Button>
    ) : null;
  const badge = (t: JobTypeRow) =>
    t.archived_at ? <StatusBadge tone="neutral" label="Archived" /> : <StatusBadge tone="done" label="In use" />;

  return (
    <ListPage
      title={SCREEN}
      testId="screen-job-types"
      actions={
        canChange ? (
          <Button variant="main" onClick={() => void navigate(paths.addType)}>
            Add job type
          </Button>
        ) : null
      }
      search={
        <span className="flex flex-col gap-4">
          {error ? <ErrorBox error={error} /> : null}
          {notice ? <FormMessage>{notice}</FormMessage> : null}
          {canChange ? (
            <span className="flex flex-wrap items-end gap-3" data-testid="next-number">
              <Field
                id="next-number"
                label={ready.nextNumber === null ? "First job number" : "Next job number"}
                hint={
                  ready.nextNumber === null
                    ? "The number your next job gets. Jobs count up from it."
                    : ready.highest === null
                      ? "The number your next job gets."
                      : `The number your next job gets. Your jobs go up to ${ready.highest}.`
                }
                inputMode="numeric"
                value={number}
                error={numberTouched ? numberProblem : null}
                onChange={(e) => setNumber(e.target.value)}
                onBlur={() => setNumberTouched(true)}
              />
              <Button variant="neutral" disabled={busy !== null} onClick={saveNumber}>
                {busy === "number" ? "Saving…" : "Save number"}
              </Button>
            </span>
          ) : (
            <Note testId="next-number">
              {ready.nextNumber === null ? "No first job number chosen yet." : `Next job number: ${ready.nextNumber}.`}
            </Note>
          )}
        </span>
      }
      empty={
        names.types.length === 0 ? (
          <Note testId="types-empty">
            {canChange ? "No job types yet. Add the kinds of work you do, and the certifications each needs." : "No job types yet."}
          </Note>
        ) : undefined
      }
      table={
        <ListTable head={canChange ? ["Name", "Status", "Certifications needed", "Usual time", ""] : ["Name", "Status", "Certifications needed", "Usual time"]}>
          {names.types.map((t) => (
            <tr key={t.id} data-testid="job-type-row">
              <ListCell>{t.name}</ListCell>
              <ListCell>{badge(t)}</ListCell>
              <ListCell>{requiredWords(names, t.id)}</ListCell>
              <ListCell>{minutesToWords(t.usual_labour_minutes)}</ListCell>
              {canChange ? (
                <ListCell className="text-right">
                  <span className="flex justify-end gap-2">
                    {editButton(t)}
                    {archiveButton(t)}
                  </span>
                </ListCell>
              ) : null}
            </tr>
          ))}
        </ListTable>
      }
      cards={
        <ListCards>
          {names.types.map((t) => (
            <ListCard
              key={t.id}
              testId="job-type-card"
              title={t.name}
              badge={badge(t)}
              facts={[requiredWords(names, t.id), minutesToWords(t.usual_labour_minutes)].filter(Boolean).join(" · ")}
              actions={
                canChange ? (
                  <>
                    {editButton(t)}
                    {archiveButton(t)}
                  </>
                ) : null
              }
            />
          ))}
        </ListCards>
      }
    />
  );
}

/**
 * Add or edit a job type (Form): Name (needed, unique in any case), the certifications it needs
 * (people's types that aren't archived; one already on it stays listed, marked archived), usual
 * time in hours and minutes (optional). Saved in one call (jobs_save_job_type): all or nothing.
 */
export function JobTypeForm() {
  const { typeId } = useParams();
  const title = typeId ? "Edit job type" : "Add job type";
  const canChange = useCanChange();
  const load = useCallback(async () => loadNames(), []);
  const { state, reload } = useLoad(load, "TYPE-FORM", title, "We couldn't find that job type.");
  if (!canChange) {
    return (
      <FormPage title={title} testId="screen-job-type-form">
        <FormMessage>{MESSAGES.changers} Ask your admin.</FormMessage>
      </FormPage>
    );
  }
  if (state.status !== "ready") return <NotReady title={title} testId="screen-job-type-form" state={state} reload={() => void reload()} />;
  const type = typeId ? state.data.types.find((t) => t.id === typeId) : undefined;
  if (typeId && !type) {
    return (
      <FormPage title={title} testId="screen-job-type-form">
        <FormMessage>We couldn't find that job type.</FormMessage>
      </FormPage>
    );
  }
  return <JobTypeFormView key={typeId ?? "new"} title={title} names={state.data} type={type ?? null} />;
}

function JobTypeFormView({ title, names, type }: { title: string; names: Names; type: JobTypeRow | null }) {
  const navigate = useNavigate();
  const business = useBusiness();
  const { refreshSetup } = useSession();
  const start = {
    name: type?.name ?? "",
    kinds: [...(type ? (names.required.get(type.id) ?? []) : [])].sort(),
    ...splitMinutes(type?.usual_labour_minutes),
  };
  const [name, setName] = useState(start.name);
  const [kinds, setKinds] = useState<string[]>(start.kinds);
  const [hours, setHours] = useState(start.hours);
  const [minutes, setMinutes] = useState(start.minutes);
  const [touched, setTouched] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const dirty = name !== start.name || hours !== start.hours || minutes !== start.minutes || [...kinds].sort().join() !== start.kinds.join();
  useAskBeforeLeaving(dirty && !busy);

  const nameProblem = checkJobTypeName(name, names.types.filter((t) => t.id !== type?.id));
  const time = readHoursMinutes(hours, minutes);
  const offered = names.kinds.filter((k) => !k.archived || kinds.includes(k.id));

  const save = async () => {
    if (busy) return;
    setTouched(true);
    setError(null);
    const problems = [nameProblem, time.problem].filter((p): p is string => !!p);
    if (problems.length) {
      setError(makeError(`Fix these, then save again: ${problems.join(" ")}`, "TYPE-CHECK", title, business));
      return;
    }
    setBusy(true);
    try {
      const { error: e } = await db().rpc("jobs_save_job_type", {
        job_type_id: type?.id ?? null,
        name: name.trim(),
        usual_labour_minutes: time.minutes,
        kind_ids: kinds,
      });
      if (e) {
        setError(saveError(e, "job type", "TYPE-SAVE", title, business));
        return;
      }
      await refreshSetup();
      void navigate(paths.types);
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, "TYPE-SAVE-NETWORK", title, business));
    } finally {
      setBusy(false);
    }
  };

  return (
    <FormPage
      title={type ? `Edit ${type.name}` : title}
      testId="screen-job-type-form"
      onSubmit={() => void save()}
      actions={
        <>
          <Button variant="neutral" onClick={() => void navigate(paths.types)} disabled={busy}>
            Cancel
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
            {busy ? "Saving…" : "Save job type"}
          </Button>
        </>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      <Field
        id="type-name"
        label="Name"
        hint="The kind of work, e.g. Hydraulic pump rebuild."
        value={name}
        error={touched ? nameProblem : null}
        onChange={(e) => setName(e.target.value)}
        onBlur={() => setTouched(true)}
      />
      <fieldset className="m-0 flex flex-col gap-3 border-0 p-0" data-testid="type-certifications">
        <legend className="mb-2 text-body font-medium text-text">Certifications needed</legend>
        {offered.length === 0 ? (
          <Note>No certification types yet. Add them under People, or leave this empty: anyone active can do this work.</Note>
        ) : (
          offered.map((k) => (
            <CheckboxField
              key={k.id}
              id={`kind-${k.id}`}
              label={k.archived ? `${k.name} (archived)` : k.name}
              checked={kinds.includes(k.id)}
              onChange={(e) => setKinds((list) => (e.target.checked ? [...list, k.id] : list.filter((x) => x !== k.id)))}
            />
          ))
        )}
        <Note>None ticked: anyone active can do this work.</Note>
      </fieldset>
      <span className="flex flex-wrap gap-3">
        <Field
          id="type-hours"
          label="Usual time: hours"
          inputMode="numeric"
          value={hours}
          error={touched ? time.problem : null}
          onChange={(e) => setHours(e.target.value)}
          onBlur={() => setTouched(true)}
        />
        <Field id="type-minutes" label="Minutes" inputMode="numeric" value={minutes} onChange={(e) => setMinutes(e.target.value)} onBlur={() => setTouched(true)} />
      </span>
    </FormPage>
  );
}
