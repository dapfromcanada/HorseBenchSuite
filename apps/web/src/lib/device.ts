import { useSyncExternalStore } from "react";

/**
 * Desktop or touch layout (GUI_Standards.md §6): decided by touch, not by screen size. A tablet
 * with a keyboard and trackpad reports a fine main pointer and gets the desktop layout.
 *
 * Each person can override it (no settings screen yet: saved per browser under hbs.layout),
 * and can mirror the touch layout for the left hand (hbs.hand = "left").
 */

export type Layout = "desktop" | "touch";
const TOUCH_QUERY = "(pointer: coarse)";

function storage(key: string): string | null {
  try {
    return window.localStorage.getItem(key);
  } catch {
    return null;
  }
}

function currentLayout(): Layout {
  const override = storage("hbs.layout");
  if (override === "desktop" || override === "touch") return override;
  return window.matchMedia(TOUCH_QUERY).matches ? "touch" : "desktop";
}

function subscribe(onChange: () => void): () => void {
  const mq = window.matchMedia(TOUCH_QUERY);
  mq.addEventListener("change", onChange);
  window.addEventListener("storage", onChange);
  return () => {
    mq.removeEventListener("change", onChange);
    window.removeEventListener("storage", onChange);
  };
}

export function useLayout(): Layout {
  return useSyncExternalStore(subscribe, currentLayout, () => "desktop");
}

export function useLeftHanded(): boolean {
  return useSyncExternalStore(subscribe, () => storage("hbs.hand") === "left", () => false);
}
