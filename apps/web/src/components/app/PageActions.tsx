import type { ReactNode } from "react";
import { createPortal } from "react-dom";
import { cn } from "@/lib/cn";
import { useFrame } from "./AppFrame";

/**
 * A page's buttons (GUI_Standards.md §6): the main button last. On desktop they stay where the
 * page puts them (`className`). On touch they move to the frame's bottom area above the menu, in
 * thumb reach: bottom right, the main button nearest the thumb; mirrored (bottom left) for a
 * left-handed person. Used by FormPage, ListPage and DetailPage.
 */
export function PageActions({ children, className }: { children?: ReactNode; className?: string }) {
  const { layout, actionsTarget, leftHanded } = useFrame();
  if (!children) return null;
  if (layout === "touch" && actionsTarget) return createPortal(children, actionsTarget);
  return (
    <div className={cn("flex flex-wrap gap-3", layout === "touch" && leftHanded ? "justify-start" : "justify-end", className)}>
      {children}
    </div>
  );
}
