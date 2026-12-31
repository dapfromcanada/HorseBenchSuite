import { useState, type ReactNode } from "react";
import { cn } from "@/lib/cn";
import { useFrame } from "./AppFrame";
import { PageActions } from "./PageActions";

/**
 * The Detail page layout (GUI_Standards.md §8): one job, one customer, one machine, one person.
 * Title with its status badge, the page's buttons (beside the title on desktop; bottom right in
 * thumb reach on touch, §6), tabs, and a side panel of key facts. The side
 * panel is on desktop only; on touch it becomes the first card, above the tabs (§4 "Tabs and side
 * panel").
 *
 * First built by customers (modules/customers/ui/parts.tsx); same props.
 */
export type Fact = { label: string; value: ReactNode };
export type Tab = { id: string; label: string; content: ReactNode };

export function DetailPage({
  title,
  badge,
  facts,
  tabs,
  actions,
  testId,
}: {
  title: string;
  /** The page's status badge (StatusBadge), shown next to the title. */
  badge?: ReactNode;
  facts: Fact[];
  /** At least one tab. The first is open at the start. */
  tabs: Tab[];
  /** The page's buttons, main button last: at most one main button (§4). */
  actions?: ReactNode;
  testId?: string;
}) {
  const { layout } = useFrame();
  const [open, setOpen] = useState(tabs[0]?.id ?? "");
  const current = tabs.find((t) => t.id === open) ?? tabs[0];
  const touch = layout === "touch";
  return (
    <section data-testid={testId} className="flex w-full flex-col gap-6">
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div className="flex min-w-0 flex-wrap items-center gap-3">
          <h1 className="m-0 min-w-0 text-title font-semibold text-text wrap-anywhere">{title}</h1>
          {badge}
        </div>
        <PageActions>{actions}</PageActions>
      </div>
      <div className={cn("flex gap-6", touch ? "flex-col" : "flex-row-reverse items-start")}>
        <dl
          data-testid="detail-facts"
          className={cn(
            "m-0 flex flex-col gap-4 rounded-card border border-border bg-surface p-4",
            touch ? "" : "w-menu shrink-0",
          )}
        >
          {facts.map((f) => (
            <div key={f.label} className="flex flex-col gap-1">
              <dt className="text-note font-semibold text-text-muted">{f.label}</dt>
              <dd className="m-0 text-body text-text wrap-anywhere">{f.value}</dd>
            </div>
          ))}
        </dl>
        <div className="flex min-w-0 flex-1 flex-col gap-4">
          <div role="tablist" className="flex flex-wrap gap-2 border-b border-border">
            {tabs.map((t) => (
              <button
                key={t.id}
                type="button"
                role="tab"
                id={`tab-${t.id}`}
                aria-selected={t.id === current?.id}
                aria-controls={`tabpanel-${t.id}`}
                onClick={() => setOpen(t.id)}
                className={cn(
                  "min-h-touch cursor-pointer border-0 border-b-2 bg-transparent px-3 text-body",
                  t.id === current?.id ? "border-primary font-semibold text-text" : "border-transparent text-text-muted",
                )}
              >
                {t.label}
              </button>
            ))}
          </div>
          {current ? (
            <div role="tabpanel" id={`tabpanel-${current.id}`} aria-labelledby={`tab-${current.id}`}>
              {current.content}
            </div>
          ) : null}
        </div>
      </div>
    </section>
  );
}
