import { useState } from "react";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Field } from "@/components/app/FormPage";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { db, saveError, useMe } from "./data";
import { checkRecallReason, recallQuestion } from "./rules";

/**
 * Recall (SPEC Phase 2 "Screens"): scheduling's piece of jobs' Job page, shown there when the job
 * is out on a tablet (agreed with jobs by mail, 2026-12-07). The shared confirm dialog:
 * "Recall job 1361 from Tom Kowalczyk's tablet?", a reason box, "Recall" / "Keep it out".
 * A blank reason is refused here ("Say why you're recalling it.") and again by the database.
 * Recall runs scheduling_recall: the job goes back to scheduled, same person and day, and the
 * tablet is told at its next sync. Any refusal shows in the error box and the dialog stays open.
 */
export function RecallDialog({
  jobId,
  jobNumber,
  outOn,
  onRecalled,
  onClose,
}: {
  jobId: string;
  jobNumber: number;
  /** Whose tablet: jobs_checkout_v1.person_name. */
  outOn: string;
  onRecalled: () => void;
  onClose: () => void;
}) {
  const { business } = useMe();
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const title = recallQuestion(jobNumber, outOn);

  const recall = async () => {
    if (busy) return;
    setError(null);
    const r = checkRecallReason(reason);
    if (r.problem) {
      setError(makeError(r.problem, "RECALL-CHECK", title, business));
      return;
    }
    setBusy(true);
    try {
      const { error: e } = await db().rpc("scheduling_recall", { job_id: jobId, reason: r.reason });
      if (e) {
        setError(saveError(e, "recall", "RECALL", title, business));
        return;
      }
      onRecalled();
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, "RECALL-NETWORK", title, business));
    } finally {
      setBusy(false);
    }
  };

  return (
    <ConfirmDialog
      title={title}
      message={<Field id="recall-reason" label="Reason" value={reason} onChange={(e) => setReason(e.target.value)} />}
      confirmLabel="Recall"
      cancelLabel="Keep it out"
      busyLabel="Recalling…"
      busy={busy}
      onConfirm={() => void recall()}
      onCancel={onClose}
    >
      {error ? <ErrorBox error={error} /> : null}
    </ConfirmDialog>
  );
}
