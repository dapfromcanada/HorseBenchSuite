import type { ReactNode } from "react";
import { ErrorBox } from "@/components/app/ErrorBox";
import { StatusBadge } from "@/components/app/StatusBadge";
import { Button } from "@/components/ui/button";
import type { AppError } from "@/lib/errors";
import { STATUS_WORDS, statusTone, type OrderStatus } from "./rules";

export function Note({ children, testId }: { children: ReactNode; testId?: string }) {
  return (
    <p data-testid={testId} className="m-0 text-body text-text-muted">
      {children}
    </p>
  );
}

/** Warnings that never block (short parts, certifications): a plain list in the warning colours. */
export function Warnings({ items, testId }: { items: string[]; testId?: string }) {
  if (items.length === 0) return null;
  return (
    <ul data-testid={testId} className="m-0 flex list-none flex-col gap-1 rounded-card bg-warning-bg p-3 text-body text-warning-text">
      {items.map((w) => (
        <li key={w}>Warning: {w}</li>
      ))}
    </ul>
  );
}

export function OrderBadge({ status }: { status: OrderStatus }) {
  return <StatusBadge tone={statusTone(status)} label={STATUS_WORDS[status]} testId="order-status" />;
}

/** A page whose data isn't ready: "Loading…", or the error box with "Try again". */
export function NotReady({ error, onRetry }: { error: AppError | null; onRetry: () => void }) {
  if (!error) return <Note>Loading…</Note>;
  return (
    <div className="flex flex-col gap-4">
      <ErrorBox error={error} />
      <div>
        <Button onClick={onRetry}>Try again</Button>
      </div>
    </div>
  );
}

export function Th({ children, right }: { children: ReactNode; right?: boolean }) {
  return (
    <th
      scope="col"
      className={`sticky top-0 border-b border-border bg-background px-3 py-2 text-note font-semibold text-text-muted ${right ? "text-right" : ""}`}
    >
      {children}
    </th>
  );
}
