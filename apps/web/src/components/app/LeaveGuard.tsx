import { useEffect, useRef, useState } from "react";
import { useNavigate } from "react-router";
import { ConfirmDialog } from "./ConfirmDialog";

/**
 * "Leaving a form with unsaved changes asks first" (GUI_Standards.md §10; second exploratory pass
 * #3). While `dirty`:
 * - a click on a link inside the app (the menu, a link on the page) asks "Leave without saving?
 *   Your changes will be lost." with Stay and Leave; Leave then goes where the link pointed;
 * - the browser's Back (or Forward) inside the app asks the same; the page stays put until Leave;
 * - reloading, closing the tab, or Back to a page outside the app gets the browser's own question
 *   (browsers don't let a page choose those words).
 * The page's own moves (Save, then on to the saved row; Cancel) never ask: they don't use a link
 * or Back. Links are caught on window before React Router or a module's own guard sees them, so a
 * module that already asks with window.confirm doesn't ask twice.
 */

type Guard = { here: number; onBack: (delta: number) => void };
let guard: Guard | null = null;
/** Pops we cause ourselves (the step back to the form): nobody else sees them. */
let skipPops = 0;
/** After Leave: the next pop goes through to React Router. */
let passing = false;

const historyIndex = () => (window.history.state as { idx?: number } | null)?.idx ?? 0;

// Added when this file loads, before React Router starts listening, so this listener runs first
// and can keep the router from seeing a Back that the person hasn't agreed to yet.
if (typeof window !== "undefined") {
  window.addEventListener("popstate", (e) => {
    if (skipPops > 0) {
      skipPops -= 1;
      e.stopImmediatePropagation();
      return;
    }
    if (!guard || passing) return;
    const delta = historyIndex() - guard.here;
    e.stopImmediatePropagation();
    if (delta === 0) return;
    // The browser has already moved: step back to the form, then ask.
    skipPops += 1;
    window.history.go(-delta);
    guard.onBack(delta);
  });
}

export function useLeaveGuard(dirty: boolean) {
  const navigate = useNavigate();
  const [asking, setAsking] = useState<null | { kind: "link"; to: string } | { kind: "back"; delta: number }>(null);
  const leaving = useRef(false);

  useEffect(() => {
    if (!dirty) return;
    leaving.current = false;
    const mine: Guard = { here: historyIndex(), onBack: (delta) => setAsking({ kind: "back", delta }) };
    guard = mine;

    const onUnload = (e: BeforeUnloadEvent) => {
      if (leaving.current) return;
      e.preventDefault();
      e.returnValue = "";
    };
    const onClick = (e: MouseEvent) => {
      if (leaving.current || e.defaultPrevented || e.button !== 0) return;
      if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
      const link = (e.target as Element | null)?.closest?.("a[href]") as HTMLAnchorElement | null;
      if (!link || link.hasAttribute("download") || (link.target && link.target !== "_self")) return;
      const url = new URL(link.href, window.location.href);
      if (url.origin !== window.location.origin) return;
      const to = url.pathname + url.search + url.hash;
      if (to === window.location.pathname + window.location.search + window.location.hash) return;
      e.preventDefault();
      e.stopImmediatePropagation();
      setAsking({ kind: "link", to });
    };
    window.addEventListener("beforeunload", onUnload);
    window.addEventListener("click", onClick, true);
    return () => {
      window.removeEventListener("beforeunload", onUnload);
      window.removeEventListener("click", onClick, true);
      if (guard === mine) guard = null;
      passing = false;
    };
  }, [dirty]);

  const leave = () => {
    const a = asking;
    setAsking(null);
    if (!a) return;
    leaving.current = true;
    if (a.kind === "link") {
      void navigate(a.to);
    } else {
      passing = true;
      window.history.go(a.delta);
    }
  };

  return asking ? (
    <ConfirmDialog
      title="Leave without saving?"
      message="Your changes will be lost."
      confirmLabel="Leave"
      cancelLabel="Stay"
      busy={false}
      onConfirm={leave}
      onCancel={() => setAsking(null)}
    />
  ) : null;
}
