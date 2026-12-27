import type { ReactNode } from "react";
import { ErrorBox } from "@/components/app/ErrorBox";
import { FormMessage, FormPage } from "@/components/app/FormPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import type { Loaded } from "./data";
import { listBadges } from "./rules";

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

/** A part's badges (rules.ts listBadges): Out or Low, Count this part when flagged, or Archived. */
export function PartBadges({ part }: { part: { onHand: number; reorder_level: number; archived: boolean; warning?: string | null } }) {
  return (
    <span className="inline-flex flex-wrap gap-2">
      {listBadges(part).map((b) => (
        <StatusBadge key={b.testId} tone={b.tone} label={b.label} testId={b.testId} />
      ))}
    </span>
  );
}

/** A save the database confirmed (explore-phase5 #8, #18): "Counted. 18 at Shop; the flag is cleared." */
export function SavedNote({ text, testId = "saved-note" }: { text: string; testId?: string }) {
  return (
    <p data-testid={testId} role="status" className="m-0 rounded-card border border-success-text bg-success-bg p-4 text-body font-medium text-success-text">
      {text}
    </p>
  );
}

/** A small table inside a tab: numbers right-aligned (§8), header stays on top. */
export function SmallTable({ head, right = [], children, testId }: { head: string[]; right?: number[]; children: ReactNode; testId?: string }) {
  return (
    <table data-testid={testId} className="w-full border-collapse text-left text-body">
      <thead>
        <tr>
          {head.map((h, i) => (
            <th
              key={h}
              scope="col"
              className={`border-b border-border px-3 py-2 text-note font-semibold text-text-muted ${right.includes(i) ? "text-right" : ""}`}
            >
              {h}
            </th>
          ))}
        </tr>
      </thead>
      <tbody>{children}</tbody>
    </table>
  );
}

export function Cell({ children, right, nowrap, testId }: { children?: ReactNode; right?: boolean; nowrap?: boolean; testId?: string }) {
  return (
    <td
      data-testid={testId}
      className={`border-b border-border px-3 py-3 align-middle ${right ? "text-right" : ""} ${right || nowrap ? "whitespace-nowrap" : ""}`}
    >
      {children}
    </td>
  );
}

/**
 * After a save took a location below zero (slice 5.8): the database's sentence, "Saved. Count this
 * part: Shop now shows -2 of SK-220.", in a yellow box. The words say it, not the colour alone.
 */
export function ShelfNote({ text, testId = "shelf-note" }: { text: string | null; testId?: string }) {
  if (!text) return null;
  return (
    <p data-testid={testId} role="status" className="m-0 rounded-card border border-warning-text bg-warning-bg p-4 text-body font-medium text-warning-text">
      {text}
    </p>
  );
}