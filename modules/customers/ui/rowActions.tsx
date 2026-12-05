import { useState } from "react";
import { ConfirmDialog } from "@/components/app/ConfirmDialog";
import { ErrorBox } from "@/components/app/ErrorBox";
import { Button } from "@/components/ui/button";
import { makeError, type AppError } from "@/lib/errors";
import { CANT_REACH_MESSAGE } from "@/lib/supabase";
import { db, saveError, useBusiness } from "./data";

export type Kind = "customer" | "site" | "equipment";

const TABLE: Record<Kind, string> = {
  customer: "customers",
  site: "customer_sites",
  equipment: "customer_equipment",
};
const WORD: Record<Kind, string> = { customer: "customer", site: "site", equipment: "equipment" };

/**
 * Archive / Bring back and Delete for one customer, site or machine (SPEC "Rules": archived
 * things take no new work; nothing with history is deleted). Delete always asks first and names
 * the thing (GUI_Standards §4 "Confirm dialog"); the database refuses anything with jobs, and its
 * words are shown in the dialog. Returns the buttons, the dialog and any error to show.
 */
export function useRowActions({
  kind,
  id,
  name,
  archived,
  screen,
  deleteNote,
  onChanged,
  onDeleted,
}: {
  kind: Kind;
  id: string;
  name: string;
  archived: boolean;
  screen: string;
  /** What else goes with it, e.g. "Its 2 sites and 4 machines are deleted too." */
  deleteNote?: string;
  onChanged: () => void;
  onDeleted: () => void;
}) {
  const business = useBusiness();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<AppError | null>(null);
  const [asking, setAsking] = useState(false);
  const [deleteError, setDeleteError] = useState<AppError | null>(null);
  const code = `CUST-${kind.toUpperCase()}`;

  const archive = async (on: boolean) => {
    if (busy) return;
    setBusy(true);
    setError(null);
    try {
      const { data, error: e } = await db()
        .from(TABLE[kind])
        .update({ archived_at: on ? new Date().toISOString() : null })
        .eq("id", id)
        .select("id")
        .maybeSingle();
      if (e || !data) {
        setError(saveError(e, WORD[kind], `${code}-ARCHIVE`, screen, business));
        return;
      }
      onChanged();
    } catch {
      setError(makeError(CANT_REACH_MESSAGE, `${code}-NETWORK`, screen, business));
    } finally {
      setBusy(false);
    }
  };

  const remove = async () => {
    if (busy) return;
    setBusy(true);
    setDeleteError(null);
    try {
      const { error: e } = await db().rpc("customers_delete", { what: kind, id });
      if (e) {
        setDeleteError(saveError(e, WORD[kind], `${code}-DELETE`, screen, business));
        return;
      }
      setAsking(false);
      onDeleted();
    } catch {
      setDeleteError(makeError(CANT_REACH_MESSAGE, `${code}-NETWORK`, screen, business));
    } finally {
      setBusy(false);
    }
  };

  const buttons = (
    <>
      <Button variant="neutral" disabled={busy} onClick={() => void archive(!archived)}>
        {archived ? "Bring back" : "Archive"}
      </Button>
      <Button
        variant="neutral"
        disabled={busy}
        onClick={() => {
          setDeleteError(null);
          setAsking(true);
        }}
      >
        Delete
      </Button>
    </>
  );

  const dialog = asking ? (
    <ConfirmDialog
      title={`Delete ${name}?`}
      message={`${name} is deleted for good. ${deleteNote ?? ""} Anything with jobs can't be deleted: archive it instead.`.replace(/\s+/g, " ")}
      confirmLabel={`Delete ${WORD[kind]}`}
      busy={busy}
      onConfirm={() => void remove()}
      onCancel={() => setAsking(false)}
    >
      {deleteError ? <ErrorBox error={deleteError} /> : null}
    </ConfirmDialog>
  ) : null;

  return { buttons, dialog, error: error ? <ErrorBox error={error} /> : null };
}
