import { useState, type ReactNode } from "react";
import { useFrame } from "@/components/app/AppFrame";
import { CheckboxField } from "@/components/app/ChoiceFields";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { cn } from "@/lib/cn";

/**
 * FIRST COPIES of layout pieces the shell doesn't have yet (GUI_Standards.md §4, §8), built only
 * from tokens and the shared components, like foundation's first fields.tsx. Shell is asked by
 * mail to move them to apps/web/src/components/app/ with stories; the screens then switch their
 * imports. Until then nothing outside modules/customers uses them.
 *
 *   DetailPage     title with status badge, buttons, tabs; side panel of key facts on desktop,
 *                  the first card on touch (§4 "Tabs and side panel", §8 "Detail page")
 *   SearchRow      the list page's search box and filters (§4: a search box, at most 3 filters)
 *   ConfirmDialog  asks before deleting and names the thing (§4, §9)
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
  badge?: ReactNode;
  facts: Fact[];
  tabs: Tab[];
  actions?: ReactNode;
  testId?: string;
}) {
  const { layout } = useFrame();
  const [open, setOpen] = useState(tabs[0]?.id ?? "");
  const current = tabs.find((t) => t.id === open) ?? tabs[0];
  const panel = (
    <dl data-testid="detail-facts" className="m-0 flex flex-col gap-4 rounded-card border border-border bg-surface p-4">
      {facts.map((f) => (
        <div key={f.label} className="flex flex-col gap-1">
          <dt className="text-note font-semibold text-text-muted">{f.label}</dt>
          <dd className="m-0 text-body text-text">{f.value}</dd>
        </div>
      ))}
    </dl>
  );
  return (
    <section data-testid={testId} className="flex w-full flex-col gap-6">
      <div className="flex flex-wrap items-center justify-between gap-4">
        <div className="flex flex-wrap items-center gap-3">
          <h1 className="m-0 text-title font-semibold text-text">{title}</h1>
          {badge}
        </div>
        {actions ? <div className="flex flex-wrap gap-3">{actions}</div> : null}
      </div>
      <div className={cn("flex gap-6", layout === "touch" ? "flex-col" : "flex-row-reverse items-start")}>
        <div className={layout === "touch" ? "" : "w-menu shrink-0"}>{panel}</div>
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
                  "min-h-touch cursor-pointer border-0 border-b bg-transparent px-3 text-body",
                  t.id === current?.id ? "border-text font-semibold text-text" : "border-transparent text-text-muted",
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

/** Plain words inside a tab or list: an empty state, "Loading…", "Jobs come in a later step". */
export function Note({ children, testId }: { children: ReactNode; testId?: string }) {
  return (
    <p data-testid={testId} className="m-0 text-body text-text-muted">
      {children}
    </p>
  );
}

export function SearchRow({
  value,
  onChange,
  label,
  showArchived,
  onShowArchived,
}: {
  value: string;
  onChange: (v: string) => void;
  /** Says what can be searched, e.g. "Search by name, contact, phone, site or serial". */
  label: string;
  showArchived: boolean;
  onShowArchived: (v: boolean) => void;
}) {
  return (
    <div className="flex flex-wrap items-end gap-4">
      <div className="flex min-w-0 flex-1 flex-col gap-2">
        <Label htmlFor="search">{label}</Label>
        <Input id="search" type="search" value={value} onChange={(e) => onChange(e.target.value)} />
      </div>
      <CheckboxField
        id="show-archived"
        label="Show archived"
        checked={showArchived}
        onChange={(e) => onShowArchived(e.target.checked)}
      />
    </div>
  );
}

export function ConfirmDialog({
  title,
  message,
  confirmLabel,
  busy,
  onConfirm,
  onCancel,
  children,
}: {
  title: string;
  message: ReactNode;
  confirmLabel: string;
  busy: boolean;
  onConfirm: () => void;
  onCancel: () => void;
  /** An error box, if the delete was refused. */
  children?: ReactNode;
}) {
  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-background p-4">
      <div
        role="dialog"
        aria-modal="true"
        aria-labelledby="confirm-title"
        className="flex w-full max-w-form flex-col gap-4 rounded-card border border-border bg-surface p-6"
      >
        <h2 id="confirm-title" className="m-0 text-section font-semibold text-text">
          {title}
        </h2>
        <p className="m-0 text-body text-text">{message}</p>
        {children}
        <div className="flex justify-end gap-3">
          <Button variant="neutral" onClick={onCancel} disabled={busy}>
            Cancel
          </Button>
          <Button variant="main" onClick={onConfirm} disabled={busy}>
            {busy ? "Deleting…" : confirmLabel}
          </Button>
        </div>
      </div>
    </div>
  );
}
