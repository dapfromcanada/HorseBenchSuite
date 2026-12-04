import { CircleAlert, CircleCheck, type LucideIcon } from "lucide-react";
import { cn } from "@/lib/cn";

/**
 * Status badge (GUI_Standards.md §4): colour, icon and word together, so status is never shown
 * by colour alone (§11). Green always means done (§7). The one way to show a status (§9).
 */
export type BadgeTone = "done" | "todo";

const TONES: Record<BadgeTone, { icon: LucideIcon; className: string }> = {
  done: { icon: CircleCheck, className: "bg-success-bg text-success-text" },
  todo: { icon: CircleAlert, className: "bg-warning-bg text-warning-text" },
};

export function StatusBadge({ tone, label, testId }: { tone: BadgeTone; label: string; testId?: string }) {
  const { icon: Icon, className } = TONES[tone];
  return (
    <span
      data-testid={testId}
      data-tone={tone}
      className={cn("inline-flex items-center gap-2 whitespace-nowrap rounded-control px-2 text-note font-semibold", className)}
    >
      <Icon aria-hidden="true" className="size-4" />
      {label}
    </span>
  );
}
