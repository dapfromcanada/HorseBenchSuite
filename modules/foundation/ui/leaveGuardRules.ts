/** Asked before a link in the app leaves a form with unsaved changes (GUI_Standards §10, audit X8). */
export const LEAVE_QUESTION = "You have changes that aren't saved. Leave this page without saving them?";

/** What shouldAskOnClick needs to know about one click on a link. */
export type LinkClick = {
  dirty: boolean;
  button: number;
  metaKey: boolean;
  ctrlKey: boolean;
  shiftKey: boolean;
  altKey: boolean;
  defaultPrevented: boolean;
  href: string;
  target: string;
  download: boolean;
  origin: string;
  currentHref: string;
};

/**
 * True when this click would move the app to another page and lose unsaved changes: a plain left
 * click on a link to another page of this site. A new tab, a download, a modifier key, a link to
 * another site (the browser's own beforeunload question covers that) or the same page: no.
 */
export function shouldAskOnClick(c: LinkClick): boolean {
  if (!c.dirty || c.defaultPrevented) return false;
  if (c.button !== 0 || c.metaKey || c.ctrlKey || c.shiftKey || c.altKey) return false;
  if (c.download || (c.target !== "" && c.target !== "_self")) return false;
  let to: URL;
  let here: URL;
  try {
    to = new URL(c.href, c.currentHref);
    here = new URL(c.currentHref);
  } catch {
    return false;
  }
  if (to.origin !== c.origin) return false;
  return to.pathname !== here.pathname || to.search !== here.search;
}
