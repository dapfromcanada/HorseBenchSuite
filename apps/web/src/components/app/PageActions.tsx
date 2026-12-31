import type { MouseEvent, ReactNode } from "react";
import { createPortal } from "react-dom";
import { cn } from "@/lib/cn";
import { useFrame } from "./AppFrame";

/**
 * A mouse press on one of the buttons keeps the focus where it is (people's finding 3, Phase 5
 * pass). Otherwise the field being left shows its error line at mouse-down, which pushes these
 * buttons down before mouse-up, and the click is lost: Save needed a second click. The click
 * itself still happens, so Save still checks every field and says what to fix. Keyboard use is
 * unchanged. Only while a field has the focus: otherwise the button takes it as before (a dialog
 * opened from it then shows no focus ring).
 */
function keepFocus(e: MouseEvent) {
  if (e.button !== 0 || !(e.target as Element).closest("button")) return;
  if (document.activeElement?.matches("input, select, textarea")) e.preventDefault();
}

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
    <div
      onMouseDown={keepFocus}
      className={cn("flex flex-wrap gap-3", layout === "touch" && leftHanded ? "justify-start" : "justify-end", className)}>
      {children}
    </div>
  );
}
