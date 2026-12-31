import type { ReactNode } from "react";
import { cn } from "@/lib/cn";
import { useFrame } from "./AppFrame";
import { PageActions } from "./PageActions";

/**
 * The List page layout (GUI_Standards.md §8): title (and the page's main button, if it has one:
 * beside the title on desktop, bottom right in thumb reach on touch, §6),
 * then the search and filter row if the list has one (search: a SearchRow, §4), then a table on
 * desktop or cards on touch (§6). Paging is added by the first list that needs it; a short fixed
 * list (like Setup) has no search row.
 *
 * The page gives both forms of each row: `table` (desktop) and `cards` (touch), with the same
 * rows and facts (§8 "Cards").
 */
export function ListPage({
  title,
  intro,
  search,
  table,
  cards,
  empty,
  actions,
  footer,
  testId,
}: {
  title: string;
  /** One short line under the title, if the page needs it. */
  intro?: ReactNode;
  /** The search and filter row (SearchRow), for lists that need one. */
  search?: ReactNode;
  table: ReactNode;
  cards: ReactNode;
  /** Shown instead of the rows when there are none: plain words inviting the first action. */
  empty?: ReactNode;
  /** The page's buttons, main button last. */
  actions?: ReactNode;
  /** Anything under the list, on every device (Setup's Permissions link). */
  footer?: ReactNode;
  testId?: string;
}) {
  const { layout } = useFrame();
  return (
    <section data-testid={testId} className="flex w-full flex-col gap-6">
      <div className="flex flex-wrap items-center justify-between gap-4">
        <h1 className="m-0 text-title font-semibold text-text">{title}</h1>
        <PageActions>{actions}</PageActions>
      </div>
      {intro ? <div className="m-0 text-body text-text-muted">{intro}</div> : null}
      {search}
      {empty ?? (layout === "touch" ? cards : table)}
      {footer}
    </section>
  );
}

/**
 * A heading word longer than this may break anywhere (Phase 5 pass: a 60-letter certification
 * type ran off the screen as a Training matrix heading). Shorter words never break mid-word, so
 * "Qty" or "Line" stay whole even when the table is tight.
 */
const LONG_WORD = 20;
function hasLongWord(h: string): boolean {
  return h.split(/\s+/).some((w) => w.length > LONG_WORD);
}

/** A desktop table with a header that stays visible when scrolling (§8). */
export function ListTable({ head, children }: { head: string[]; children: ReactNode }) {
  return (
    <table className="w-full border-collapse text-left text-body">
      <thead>
        <tr>
          {head.map((h) => (
            <th
              key={h}
              scope="col"
              className={cn(
                "sticky top-0 border-b border-border bg-background px-3 py-2 text-note font-semibold text-text-muted",
                hasLongWord(h) && "wrap-anywhere",
              )}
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

export function ListCell({ children, className }: { children?: ReactNode; className?: string }) {
  return <td className={cn("border-b border-border px-3 py-3 align-middle", className)}>{children}</td>;
}

/** One touch card: the first line (name and status badge), then up to two facts, then buttons. */
export function ListCard({
  title,
  badge,
  facts,
  actions,
  testId,
}: {
  title: ReactNode;
  badge?: ReactNode;
  facts?: ReactNode;
  actions?: ReactNode;
  testId?: string;
}) {
  return (
    <li data-testid={testId} className="flex flex-col gap-2 rounded-control border border-border bg-surface p-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <span className="min-w-0 text-emphasis font-semibold text-text wrap-anywhere">{title}</span>
        {badge}
      </div>
      {facts ? <div className="text-body text-text-muted wrap-anywhere">{facts}</div> : null}
      {actions ? <div className="flex justify-end gap-3">{actions}</div> : null}
    </li>
  );
}

export function ListCards({ children }: { children: ReactNode }) {
  return <ul className="m-0 flex list-none flex-col gap-3 p-0">{children}</ul>;
}
