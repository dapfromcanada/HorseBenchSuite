import { useCallback, useEffect, useState } from "react";
import { useNavigate, useParams } from "react-router";
import { SelectField } from "@/components/app/ChoiceFields";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field, FORM_ID, FormMessage, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { db, JOB_COLUMNS, loadCheckouts, loadNames, loadShopToday, must, saveError, useAskBeforeLeaving, useBusiness, useCanChange, useLoad, type JobRow, type Names } from "./data";
import { NotReady, WarningBox } from "./parts";
import { paths } from "./paths";
import { checkJob, dueDateWarning, EMPTY_JOB, finalWords, jobRow, MESSAGES, outMessage, problemList, type JobFields } from "./rules";

type Data = { names: Names; job: JobRow | null; hasNumber: boolean; outWith: string | null; today: string };

/**
 * Job form (SPEC "Screens": Form). Customer, then site (only that customer's), then machine (only
 * that site's, optional), job type, description, due date. Archived customers, sites, machines and
 * job types aren't offered (a job being edited keeps its own). Each rule is checked when leaving a
 * field and again on Save; the database checks them again (customers_check_place for the place).
 * A new job gets its number from the database. Done and cancelled jobs can't be edited, and a job
 * out on a tablet says "This job is out on <tech>'s tablet. Recall it first." instead of the form.
 */
export function JobForm() {
  const { jobId } = useParams();
  const editing = !!jobId;
  const title = editing ? "Edit job" : "Add job";
  const testId = "screen-job-form";
  const canChange = useCanChange();

  const load = useCallback(async (): Promise<Data | null> => {
    const client = db();
    const [names, j, n, checkouts, today] = await Promise.all([
      loadNames(),
      jobId ? client.from("jobs").select(JOB_COLUMNS).eq("id", jobId).maybeSingle() : Promise.resolve({ data: null, error: null }),
      client.from("job_numbers").select("next_number"),
      jobId ? loadCheckouts([jobId]) : Promise.resolve(null),
      loadShopToday(),
    ]);
    const job = must(j) as JobRow | null;
    if (jobId && !job) return null;
    return { names, job, hasNumber: ((must(n) ?? []) as unknown[]).length > 0, outWith: (jobId && checkouts?.get(jobId)?.person_name) || null, today };
  }, [jobId]);
  const { state, reload } = useLoad(load, "JOB-FORM", title, "We couldn't find that job.");

  if (!canChange) {
    return (
      <FormPage title={title} testId={testId}>
        <FormMessage>{MESSAGES.changers} Ask your admin.</FormMessage>
      </FormPage>
    );
  }
  if (state.status !== "ready") return <NotReady title={title} testId={testId} state={state} reload={() => void reload()} />;
  return <JobFormView key={jobId ?? "new"} title={title} testId={testId} data={state.data} />;
}

function JobFormView({ title, testId, data }: { title: string; testId: string; data: Data }) {
  const { names, job, hasNumber, outWith, today } = data;
  const navigate = useNavigate();
  const business = useBusiness();
  const initial: JobFields = job
    ? {
        customerId: job.customer_id,
        siteId: job.site_id,
        equipmentId: job.equipment_id ?? "",
        jobTypeId: job.job_type_id,
        description: job.description,
        dueOn: job.due_on ?? "",
      }
    : EMPTY_JOB;
  const [saved, setSaved] = useState<JobFields>(initial);
  const [form, setForm] = useState<JobFields>(initial);
  const [touched, setTouched] = useState<Partial<Record<keyof JobFields, boolean>>>({});
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const problems = checkJob(form);
  const dirty = (Object.keys(form) as (keyof JobFields)[]).some((k) => form[k] !== saved[k]);
  useAskBeforeLeaving(dirty);

  // Offered: what isn't archived, plus whatever this job already points at.
  const keep = (archived: boolean, id: string, own: string | null | undefined) => !archived || id === own;
  const customers = names.customers.filter((c) => keep(c.archived, c.id, job?.customer_id));
  const sites = names.sites.filter((s) => s.customer_id === form.customerId && keep(s.archived, s.id, job?.site_id));
  const machines = names.machines.filter((m) => m.site_id === form.siteId && keep(m.archived, m.id, job?.equipment_id));
  const types = names.types.filter((t) => keep(!!t.archived_at, t.id, job?.job_type_id));

  // A customer with one site: that site is picked for you.
  useEffect(() => {
    if (form.customerId && !form.siteId && sites.length === 1 && sites[0]) {
      const only = sites[0].id;
      setForm((f) => ({ ...f, siteId: only }));
    }
  }, [form.customerId, form.siteId, sites]);

  // A job out on a tablet: say so instead of a form whose Save would be refused (X9).
  const final = job ? (job.status === "checked_out" ? outMessage(outWith) : finalWords(job.status)) : null;
  if (final && job) {
    return (
      <FormPage title={title} testId={testId} actions={<Button onClick={() => void navigate(paths.job(job.id))}>Back to job {job.number}</Button>}>
        <FormMessage>{final}</FormMessage>
      </FormPage>
    );
  }
  // Setup first (SPEC "Setup step"): say so before the person fills anything in.
  const setupMissing = !job && (!names.types.some((t) => !t.archived_at) ? MESSAGES.firstType : !hasNumber ? MESSAGES.firstNumber : null);
  if (setupMissing) {
    return (
      <FormPage
        title={title}
        testId={testId}
        actions={
          <Button variant="main" onClick={() => void navigate(paths.types)}>
            Go to job types
          </Button>
        }
      >
        <FormMessage>{setupMissing}</FormMessage>
      </FormPage>
    );
  }

  const field = (k: keyof JobFields) => ({
    value: form[k],
    error: touched[k] ? (problems[k] ?? null) : null,
    onBlur: () => setTouched((t) => ({ ...t, [k]: true })),
  });
  const set = (k: keyof JobFields, v: string) =>
    setForm((f) => {
      if (k === "customerId") return { ...f, customerId: v, siteId: "", equipmentId: "" };
      if (k === "siteId") return { ...f, siteId: v, equipmentId: "" };
      return { ...f, [k]: v };
    });

  const submit = async () => {
    if (busy) return;
    setError(null);
    setTouched({ customerId: true, siteId: true, jobTypeId: true, description: true });
    const list = problemList(problems);
    if (list.length) {
      setError(makeError(`Fix these, then save again: ${list.join(" ")}`, "JOB-SAVE-CHECK", title, business));
      return;
    }
    setBusy(true);
    try {
      const client = db();
      const row = jobRow(form);
      const r = job
        ? await client.from("jobs").update(row).eq("id", job.id).select("id").single()
        : await client.from("jobs").insert(row).select("id").single();
      if (r.error) {
        setError(saveError(r.error, "job", "JOB-SAVE", title, business));
        return;
      }
      setSaved(form);
      void navigate(paths.job((r.data as { id: string }).id));
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, "JOB-SAVE-NETWORK", title, business));
    } finally {
      setBusy(false);
    }
  };

  return (
    <FormPage
      title={job ? `Edit job ${job.number}` : title}
      testId={testId}
      onSubmit={() => void submit()}
      actions={
        <>
          <Button variant="neutral" onClick={() => void navigate(job ? paths.job(job.id) : paths.jobs)} disabled={busy}>
            Cancel
          </Button>
          <Button variant="main" type="submit" form={FORM_ID} disabled={busy}>
            {busy ? "Saving…" : "Save job"}
          </Button>
        </>
      }
    >
      {error ? <ErrorBox error={error} /> : null}
      <SelectField
        id="job-customer"
        label="Customer"
        placeholder="Choose a customer"
        options={customers.map((c) => ({ value: c.id, label: c.name }))}
        {...field("customerId")}
        onChange={(e) => set("customerId", e.target.value)}
      />
      <SelectField
        id="job-site"
        label="Site"
        placeholder={form.customerId ? "Choose a site" : "Choose a customer first"}
        disabled={!form.customerId}
        options={sites.map((s) => ({ value: s.id, label: s.name }))}
        {...field("siteId")}
        onChange={(e) => set("siteId", e.target.value)}
      />
      <SelectField
        id="job-machine"
        label="Machine (optional)"
        placeholder={form.siteId ? (machines.length ? "No machine" : "No machines at this site") : "Choose a site first"}
        disabled={!form.siteId || machines.length === 0}
        options={machines.map((m) => ({ value: m.id, label: m.serial ? `${m.name} (${m.serial})` : m.name }))}
        {...field("equipmentId")}
        onChange={(e) => set("equipmentId", e.target.value)}
      />
      <SelectField
        id="job-type"
        label="Job type"
        placeholder="Choose a job type"
        options={types.map((t) => ({ value: t.id, label: t.name }))}
        {...field("jobTypeId")}
        onChange={(e) => set("jobTypeId", e.target.value)}
      />
      <Field
        id="job-description"
        label="Description"
        hint="What needs doing, in a sentence or two."
        {...field("description")}
        onChange={(e) => set("description", e.target.value)}
      />
      <Field id="job-due" label="Due date (optional)" type="date" {...field("dueOn")} onChange={(e) => set("dueOn", e.target.value)} />
      {/* Second exploratory pass #10: a due date before today warns, never blocks (most likely a typo). */}
      <WarningBox warnings={[dueDateWarning(form.dueOn, today)].filter((w): w is string => !!w)} testId="job-due-warning" />
    </FormPage>
  );
}
