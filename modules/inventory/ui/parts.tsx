import type { ReactNode } from "react";
import { ErrorBox } from "@/components/app/ErrorBox";
import { FormMessage, FormPage } from "@/components/app/FormPage";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import type { Loaded } from "./data";
import { STOCK_BADGE, stockState } from "./rules";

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

/** A part's badges: Out or Low (inventory SPEC; rules.ts stockState), and Archived. */
export function PartBadges({ part }: { part: { onHand: number; reorder_level: number; archived: boolean } }) {
  const s = stockState(part);
  return (
    <span className="inline-flex flex-wrap gap-2">
      {part.archived ? <StatusBadge tone="neutral" label="Archived" testId="part-archived" /> : null}
      {!part.archived && s !== "ok" ? (
        <StatusBadge tone={STOCK_BADGE[s].tone} label={STOCK_BADGE[s].label} testId={`part-${s}`} />
      ) : null}
    </span>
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