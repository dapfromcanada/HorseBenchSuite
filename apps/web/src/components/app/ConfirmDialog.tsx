import { useEffect, useRef, type ReactNode } from "react";
import { Button } from "@/components/ui/button";

/**
 * The confirm dialog (GUI_Standards.md §4, §9): the one way to ask before deleting. The title and
 * message name the thing ("Delete Milk pump #2?"). Cancel is focused first, so Enter never deletes
 * by accident; Escape cancels. Both buttons wait while the delete runs. If the delete is refused,
 * pass the error box as children and the dialog stays open.
 *
 * First built by customers (modules/customers/ui/parts.tsx); same props, plus `busyLabel` and
 * `cancelLabel` ("Keep job" where Cancel would be unclear next to "Cancel job").
 */
export function ConfirmDialog({
  title,
  message,
  confirmLabel,
  busyLabel = "Deleting…",
  cancelLabel = "Cancel",
  busy,
  onConfirm,
  onCancel,
  children,
}: {
  /** Names the thing: "Delete Milk pump #2?" */
  title: string;
  message: ReactNode;
  /** Verb first, names the thing: "Delete equipment". */
  confirmLabel: string;
  busyLabel?: string;
  /** The button that closes without doing it. */
  cancelLabel?: string;
  busy: boolean;
  onConfirm: () => void;
  onCancel: () => void;
  /** An error box, if the delete was refused. */
  children?: ReactNode;
}) {
  const box = useRef<HTMLDivElement>(null);
  useEffect(() => {
    // Cancel first: the first button in the dialog.
    box.current?.querySelector<HTMLButtonElement>("[data-confirm=cancel]")?.focus();
  }, []);
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape" && !busy) onCancel();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [busy, onCancel]);
  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-background p-4">
      <div
        ref={box}
        role="dialog"
        aria-modal="true"
        aria-labelledby="confirm-title"
        data-testid="confirm-dialog"
        className="flex w-full max-w-form flex-col gap-4 rounded-card border border-border bg-surface p-6"
      >
        <h2 id="confirm-title" className="m-0 text-section font-semibold text-text">
          {title}
        </h2>
        <div className="m-0 text-body text-text">{message}</div>
        {children}
        <div className="flex justify-end gap-3">
          <Button data-confirm="cancel" variant="neutral" onClick={onCancel} disabled={busy}>
            {cancelLabel}
          </Button>
          <Button variant="main" onClick={onConfirm} disabled={busy}>
            {busy ? busyLabel : confirmLabel}
          </Button>
        </div>
      </div>
    </div>
  );
}
