import { useEffect } from "react";
import { LEAVE_QUESTION, shouldAskOnClick } from "./leaveGuardRules";

export { LEAVE_QUESTION };

/**
 * While `dirty`, asks before leaving: closing or reloading the tab (the browser's own question)
 * and clicking a link in the app, such as the menu (LEAVE_QUESTION; "Cancel" stays on the page).
 * The click is caught on the document before React Router's links see it.
 */
export function useAskBeforeLeaving(dirty: boolean) {
  useEffect(() => {
    if (!dirty) return;
    const onUnload = (e: BeforeUnloadEvent) => e.preventDefault();
    const onClick = (e: MouseEvent) => {
      const link = (e.target as Element | null)?.closest?.("a[href]") as HTMLAnchorElement | null;
      if (!link) return;
      const ask = shouldAskOnClick({
        dirty,
        button: e.button,
        metaKey: e.metaKey,
        ctrlKey: e.ctrlKey,
        shiftKey: e.shiftKey,
        altKey: e.altKey,
        defaultPrevented: e.defaultPrevented,
        href: link.href,
        target: link.target,
        download: link.hasAttribute("download"),
        origin: window.location.origin,
        currentHref: window.location.href,
      });
      if (ask && !window.confirm(LEAVE_QUESTION)) {
        e.preventDefault();
        e.stopPropagation();
      }
    };
    window.addEventListener("beforeunload", onUnload);
    document.addEventListener("click", onClick, true);
    return () => {
      window.removeEventListener("beforeunload", onUnload);
      document.removeEventListener("click", onClick, true);
    };
  }, [dirty]);
}
