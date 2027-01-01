import { useState, type FormEvent, type InputHTMLAttributes, type ReactNode } from "react";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { cn } from "@/lib/cn";
import { useLeaveGuard } from "./LeaveGuard";
import { PageActions } from "./PageActions";

/**
 * The Form layout (GUI_Standards.md §8): one page title, labels above fields, buttons at the
 * bottom right (Cancel first, the one main button last). On touch the buttons move to the
 * bottom of the screen above the menu, in thumb reach (§6); mirrored for the left hand.
 */
export function FormPage({
  title,
  children,
  actions,
  onSubmit,
  testId,
  dirty,
}: {
  title: string;
  children: ReactNode;
  /** The page's buttons, main button last. A submit button needs form={FORM_ID}. */
  actions?: ReactNode;
  onSubmit?: () => void;
  testId?: string;
  /**
   * Whether the form has unsaved changes (§10: leaving then asks first). Leave it out and the form
   * counts as changed from the first typing in it until Save is pressed.
   */
  dirty?: boolean;
}) {
  const [typed, setTyped] = useState(false);
  const askLeaving = useLeaveGuard(dirty ?? typed);
  const handle = (e: FormEvent) => {
    e.preventDefault();
    setTyped(false);
    onSubmit?.();
  };
  return (
    <section data-testid={testId} className="mx-auto flex w-full max-w-form flex-col gap-6">
      {askLeaving}
      <h1 className="m-0 text-title font-semibold text-text">{title}</h1>
      <form id={FORM_ID} noValidate onSubmit={handle} onInput={() => setTyped(true)} className="flex flex-col gap-4">
        {children}
      </form>
      <PageActions>{actions}</PageActions>
    </section>
  );
}

export const FORM_ID = "page-form";

/** One form field: label above, the input, and a hint or error under it (§9, §10). */
export function Field({
  id,
  label,
  error,
  hint,
  ...input
}: {
  id: string;
  label: string;
  error?: string | null;
  hint?: string;
} & Omit<InputHTMLAttributes<HTMLInputElement>, "id">) {
  const note = error ?? hint;
  return (
    <div className="flex flex-col gap-2">
      <Label htmlFor={id}>{label}</Label>
      <Input
        id={id}
        aria-invalid={error ? true : undefined}
        aria-describedby={note ? `${id}-note` : undefined}
        {...input}
      />
      {note ? (
        <p id={`${id}-note`} className={cn("m-0 text-note", error ? "text-danger-text" : "text-text-muted")}>
          {note}
        </p>
      ) : null}
    </div>
  );
}

/** A read-only value shown like a field: label above, the value under it. */
export function ReadOnlyField({ label, value, testId }: { label: string; value: string; testId?: string }) {
  return (
    <div className="flex flex-col gap-2">
      <span className="text-body font-medium text-text-muted">{label}</span>
      <span data-testid={testId} className="text-emphasis text-text">
        {value}
      </span>
    </div>
  );
}

/** A plain message inside a form, e.g. "We sent a reset link." Not an error. */
export function FormMessage({ children }: { children: ReactNode }) {
  return (
    <p role="status" className="m-0 rounded-card border border-border bg-surface p-4 text-body text-text">
      {children}
    </p>
  );
}
