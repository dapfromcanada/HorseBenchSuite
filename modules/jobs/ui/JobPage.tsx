import { useCallback, useState } from "react";
import { useNavigate, useParams } from "react-router";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { DetailPage } from "@/components/app/DetailPage";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field } from "@/components/app/FormPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import {
  dateWords,
  db,
  JOB_COLUMNS,
  loadNames,
  must,
  requiredWords,
  saveError,
  useBusiness,
  useCanChange,
  useLoad,
  type JobRow,
  type Names,
} from "./data";
import { Note, NotReady } from "./parts";
import { paths } from "./paths";
import { minutesToWords, statusBadge } from "./rules";

type Data = { job: JobRow; names: Names };

const dash = (v: string | null | undefined) => (v && v.trim() ? v : "—");

/**
 * Job (SPEC "Screens": Detail page). Title "Job 1361" with its status badge; side panel: customer,
 * site, machine, job type and its certifications, due. Buttons for an Admin or office person:
 * Edit job (open or scheduled), Cancel job (open only; asks first, with an optional reason).
 * A tech sees the page read-only.
 *
 * Not here yet (slice h, with scheduling): Schedule and Mark done, and who is assigned when.
 */
export function JobPage() {
  const { jobId = "" } = useParams();
  const load = useCallback(async (): Promise<Data | null> => {
    const [j, names] = await Promise.all([db().from("jobs").select(JOB_COLUMNS).eq("id", jobId).maybeSingle(), loadNames()]);
    const job = must(j) as JobRow | null;
    return job ? { job, names } : null;
  }, [jobId]);
  const { state, reload } = useLoad(load, "JOB-PAGE", "Job", "We couldn't find that job.");
  if (state.status !== "ready") return <NotReady title="Job" testId="screen-job" state={state} reload={() => void reload()} />;
  return <JobView data={state.data} reload={() => void reload()} />;
}

function JobView({ data, reload }: { data: Data; reload: () => void }) {
  const { job, names } = data;
  const canChange = useCanChange();
  const business = useBusiness();
  const navigate = useNavigate();
  const [asking, setAsking] = useState(false);
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);

  const title = `Job ${job.number}`;
  const b = statusBadge(job.status);
  const name = <T extends { id: string; name: string }>(list: T[], id: string | null) => list.find((x) => x.id === id)?.name ?? "";
  const editable = job.status === "open" || job.status === "scheduled";

  const cancel = async () => {
    if (busy) return;
    setBusy(true);
    setError(null);
    try {
      const { error: e } = await db().rpc("jobs_cancel", { job_id: job.id, reason: reason.trim() || null });
      if (e) {
        setError(saveError(e, "job", "JOB-CANCEL", title, business));
        return;
      }
      setAsking(false);
      reload();
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, "JOB-CANCEL-NETWORK", title, business));
    } finally {
      setBusy(false);
    }
  };

  const details = (
    <div className="flex flex-col gap-4">
      <p data-testid="job-description" className="m-0 whitespace-pre-wrap text-body text-text">
        {job.description}
      </p>
      <Note>Created {dateWords(job.created_at.slice(0, 10))}.</Note>
      {job.status === "done" ? (
        <Note testId="job-done">
          Done on {dateWords(job.done_on)}. Time worked: {minutesToWords(job.labour_minutes)}.
          {job.done_note ? ` ${job.done_note}` : ""}
        </Note>
      ) : null}
      {job.status === "cancelled" ? (
        <Note testId="job-cancelled">Cancelled.{job.cancel_reason ? ` Reason: ${job.cancel_reason}` : ""}</Note>
      ) : null}
    </div>
  );

  return (
    <>
      <DetailPage
        title={title}
        badge={<StatusBadge tone={b.tone} label={b.label} />}
        testId="screen-job"
        actions={
          canChange && editable ? (
            <>
              {job.status === "open" ? (
                <Button
                  variant="neutral"
                  onClick={() => {
                    setReason("");
                    setError(null);
                    setAsking(true);
                  }}
                >
                  Cancel job
                </Button>
              ) : null}
              <Button variant="main" onClick={() => void navigate(paths.editJob(job.id))}>
                Edit job
              </Button>
            </>
          ) : null
        }
        facts={[
          { label: "Customer", value: dash(name(names.customers, job.customer_id)) },
          { label: "Site", value: dash(name(names.sites, job.site_id)) },
          { label: "Machine", value: dash(name(names.machines, job.equipment_id)) },
          { label: "Job type", value: dash(name(names.types, job.job_type_id)) },
          { label: "Certifications needed", value: requiredWords(names, job.job_type_id) },
          { label: "Due", value: dash(dateWords(job.due_on)) },
        ]}
        tabs={[{ id: "details", label: "Details", content: details }]}
      />
      {asking ? (
        <ConfirmDialog
          title={`Cancel job ${job.number}?`}
          message={
            <div className="flex flex-col gap-4">
              <span>The job stays in the list, marked Cancelled. It can't be changed after this.</span>
              <Field id="cancel-reason" label="Reason (optional)" value={reason} onChange={(e) => setReason(e.target.value)} />
            </div>
          }
          confirmLabel="Cancel job"
          cancelLabel="Keep job"
          busyLabel="Cancelling…"
          busy={busy}
          onConfirm={() => void cancel()}
          onCancel={() => setAsking(false)}
        >
          {error ? <ErrorBox error={error} /> : null}
        </ConfirmDialog>
      ) : null}
    </>
  );
}
