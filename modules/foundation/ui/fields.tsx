import type { InputHTMLAttributes, SelectHTMLAttributes } from "react";
import { Label } from "@/components/ui/label";
import { cn } from "@/lib/cn";

/**
 * Two form fields the shared kit doesn't have yet: a pick-one list and a tick box. Built the
 * same way as Field in components/app/FormPage.tsx (label above, hint or error under, tokens
 * only). They belong in components/app/ with a story (GUI_Standards.md §9); the shell is asked
 * to move them there (mail, 2026-12-04), and this file then imports them from there instead.
 */

export function SelectField({
  id,
  label,
  error,
  hint,
  placeholder,
  options,
  className,
  ...select
}: {
  id: string;
  label: string;
  error?: string | null;
  hint?: string;
  /** The first, empty choice, e.g. "Choose a province". */
  placeholder: string;
  options: ReadonlyArray<{ value: string; label: string }>;
} & Omit<SelectHTMLAttributes<HTMLSelectElement>, "id">) {
  const note = error ?? hint;
  return (
    <div className="flex flex-col gap-2">
      <Label htmlFor={id}>{label}</Label>
      <select
        id={id}
        aria-invalid={error ? true : undefined}
        aria-describedby={note ? `${id}-note` : undefined}
        className={cn(
          "w-full min-h-touch rounded-control border border-border bg-surface px-3 text-body text-text",
          "aria-invalid:border-danger-text",
          className,
        )}
        {...select}
      >
        <option value="">{placeholder}</option>
        {options.map((o) => (
          <option key={o.value} value={o.value}>
            {o.label}
          </option>
        ))}
      </select>
      {note ? (
        <p id={`${id}-note`} className={cn("m-0 text-note", error ? "text-danger-text" : "text-text-muted")}>
          {note}
        </p>
      ) : null}
    </div>
  );
}

export function CheckboxField({
  id,
  label,
  className,
  ...input
}: {
  id: string;
  label: string;
} & Omit<InputHTMLAttributes<HTMLInputElement>, "id" | "type">) {
  return (
    <div className="flex min-h-touch items-center gap-3">
      <input id={id} type="checkbox" className={cn("size-6 accent-primary", className)} {...input} />
      <Label htmlFor={id}>{label}</Label>
    </div>
  );
}
