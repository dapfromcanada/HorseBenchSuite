import type { ReactNode } from "react";
import { ErrorBox } from "@/components/app/ErrorBox";
import { FormMessage, FormPage } from "@/components/app/FormPage";
import { Button } from "@/components/ui/button";
import type { Loaded } from "./data";

/** A quiet line of text: empty states, "Loading…", "None". */
export function Note({ children, testId }: { children: ReactNode; testId?: string }) {
  return (
    <p data-testid={testId} className="m-0 text-body text-text-muted">
      {children}
    </p>
  );
}

/** A page whose data isn't ready: "Loading…", or the error box with "Try again". */
export function NotReady<T>({ title, testId, state, reload }: { title: string; testId: string; state: Loaded<T>; reload: () => void }) {
  if (state.status === "failed") {
    return (
      <FormPage title={title} testId={testId} actions={<Button onClick={reload}>Try again</Button>}>
        <ErrorBox error={state.error} />
      </FormPage>
    );
  }
  return (
    <FormPage title={title} testId={testId}>
      <FormMessage>Loading…</FormMessage>
    </FormPage>
  );
}

/**
 * Slice 5.2: certification warnings, in the warning colour, each line starting "Warning:".
 * Certifications warn, never block (Derek 2026-12-19). Nothing when there are none.
 */
export function WarningBox({ warnings, testId }: { warnings: string[]; testId?: string }) {
  if (!warnings.length) return null;
  return (
    <div role="status" data-testid={testId} className="flex flex-col gap-1 rounded-control bg-warning-bg p-4 text-body text-warning-text">
      {warnings.map((m) => (
        <p key={m} className="m-0">
          {m.startsWith("Warning:") ? m : `Warning: ${m}`}
        </p>
      ))}
    </div>
  );
}
