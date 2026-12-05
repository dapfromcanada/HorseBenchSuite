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
