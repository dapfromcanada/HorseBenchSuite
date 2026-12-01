/**
 * Errors the user sees (GUI_Standards.md §5): what happened and what to do, plus details to
 * copy: error code, date and time, screen, business. Never passwords, keys, tokens or another
 * business's data: only the fields below are ever copied, and none of them come from a form.
 */

export type AppError = {
  /** Plain words: what happened and what to do next. */
  message: string;
  /** A short, stable code we can search for, e.g. SIGNIN-WRONG. */
  code: string;
  /** When it happened. */
  at: Date;
  /** Which screen, e.g. "Sign in". */
  screen: string;
  /** The signed-in business's name, or null when nobody is signed in. */
  business: string | null;
};

export function makeError(
  message: string,
  code: string,
  screen: string,
  business: string | null = null,
): AppError {
  return { message, code, at: new Date(), screen, business };
}

/** "Dec 1, 2026, 14:05:09" (§10 date style), in the computer's time zone. */
export function formatWhen(at: Date): string {
  const date = at.toLocaleDateString("en-US", { month: "short", day: "numeric", year: "numeric" });
  const time = at.toLocaleTimeString("en-GB", { hour12: false });
  return `${date}, ${time}`;
}

export function detailLines(e: AppError): string[] {
  return [
    `Error code: ${e.code}`,
    `When: ${formatWhen(e.at)} (${e.at.toISOString()})`,
    `Screen: ${e.screen}`,
    `Business: ${e.business ?? "Not signed in"}`,
  ];
}

/** What "Copy details" puts on the clipboard: the message, then the details. */
export function copyText(e: AppError): string {
  return [e.message, "", ...detailLines(e)].join("\n");
}
