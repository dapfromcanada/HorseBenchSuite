/**
 * ai's screen checks and words (modules/ai/SPEC.md "Screens" and "Rules to enforce"), shared by
 * the Ask page, the Usage view and their Node tests (modules/ai/tests/rules.test.ts). The service
 * and the database check everything again; these only keep the screen honest. Plain TypeScript,
 * no imports: Node runs it as is.
 */

/** The SPEC's words, and the service's (modules/ai/service/hbs_ai/ask.py), word for word. */
export const MESSAGES = {
  type: "Type a question.",
  long: "Keep the question under 500 characters.",
  signIn: "Sign in to your business first.",
  aiOff: "AI help isn't turned on for this business.",
  rephrase: "I couldn't answer that one. Try asking it another way.",
  nothing: "I couldn't find anything you can see about that.",
  tooBig: "That question is too big. Try narrowing it, for example to one month.",
  broken: "AI help isn't working right now. Try again later.",
  tooFast: "You're asking too fast. Wait a minute, then try again.", // approved by Derek 2026-12-18
  offline: "Asking needs a connection.",
} as const;

/** Words of the screens (new: waiting for Derek's OK with the screenshots). */
export const WORDS = {
  askTitle: "Ask",
  questionLabel: "Your question",
  askButton: "Ask",
  asking: "Asking...",
  askAnother: "Ask another",
  howIGotThis: "How I got this",
  hideHow: "Hide how I got this",
  queryLabel: "The query",
  rowsLabel: "The rows",
  pastTitle: "My past questions",
  pastEmpty: "You haven't asked anything yet.",
  answered: "Answered",
  notAnswered: "Not answered",
  seeUsage: "See usage",
  usageTitle: "Usage",
  usageEmpty: "Nobody has asked anything this month.",
  usageAdminOnly: "Only an admin can see the usage.",
  back: "Back to Ask",
  colQuestion: "Question",
  colStatus: "Status",
  colAnswer: "Answer",
  colDate: "Date",
  colPerson: "Person",
  colQuestions: "Questions",
  colCost: "Cost ($)",
} as const;

export const MAX_QUESTION = 500;

/** The question as the person typed it, or why it can't be asked (same rule as the service). */
export function checkQuestion(text: string): string | null {
  const q = text.trim();
  if (!q) return MESSAGES.type;
  if (q.length > MAX_QUESTION) return MESSAGES.long;
  return null;
}

/** 310 -> "$3.10"; 1000 -> "$10.00". Cents are whole numbers. */
export function dollars(cents: number): string {
  const c = Math.max(0, Math.round(cents));
  const whole = Math.floor(c / 100).toLocaleString("en-US");
  return `$${whole}.${String(c % 100).padStart(2, "0")}`;
}

/** The SPEC's line for admin and office: "Used this month: $3.10 of $10.00". */
export function usedLine(usedCents: number, allowanceCents: number): string {
  return `Used this month: ${dollars(usedCents)} of ${dollars(allowanceCents)}`;
}

/** "2027-01-01" -> "January 1" (the reset day, as the database words it). */
export function resetWords(isoDate: string): string {
  const [y, m, d] = isoDate.split("-").map(Number);
  if (!y || !m || !d) return isoDate;
  const month = new Date(Date.UTC(y, m - 1, d)).toLocaleDateString("en-US", { month: "long", timeZone: "UTC" });
  return `${month} ${d}`;
}

/** The Usage view's line under the title. */
export function allowanceLine(allowanceCents: number, usedCents: number, resetsOn: string): string {
  return `Allowance: ${dollars(allowanceCents)} a month. Used: ${dollars(usedCents)}. Resets on ${resetWords(resetsOn)}.`;
}

/** "Dec 17, 2026" (GUI_Standards §10) from a timestamp. */
export function dateWords(iso: string): string {
  const at = new Date(iso);
  if (Number.isNaN(at.getTime())) return iso;
  return at.toLocaleDateString("en-US", { month: "short", day: "numeric", year: "numeric" });
}

export type QuestionStatus = "answered" | "refused" | "over_allowance" | "no_answer" | "error";

/** A past question's badge: answered is done; anything else is plainly not answered. */
export function statusBadge(status: string): { tone: "done" | "neutral"; label: string } {
  return status === "answered"
    ? { tone: "done", label: WORDS.answered }
    : { tone: "neutral", label: WORDS.notAnswered };
}

/** What the service answers (POST /ask). */
export type AskResult = {
  status: QuestionStatus | "not_asked";
  message: string;
  sql: string | null;
  rows: Record<string, unknown>[] | null;
  log_id: string | null;
};

/** Is this something the service says, word for word? Anything else is shown as "broken". */
export function isServiceMessage(text: string): boolean {
  return (
    (Object.values(MESSAGES) as string[]).includes(text) ||
    /^Your shop has used this month's AI allowance\. It resets on [A-Z][a-z]+ \d{1,2}\. Your admin can see the usage\.$/.test(text)
  );
}

/** Reads the service's reply. Anything it doesn't recognise becomes the "not working" message. */
export function readAskResult(body: unknown): AskResult {
  const broken: AskResult = { status: "error", message: MESSAGES.broken, sql: null, rows: null, log_id: null };
  if (!body || typeof body !== "object") return broken;
  const b = body as Record<string, unknown>;
  const statuses = ["answered", "refused", "over_allowance", "no_answer", "error", "not_asked"];
  if (typeof b.status !== "string" || !statuses.includes(b.status) || typeof b.message !== "string") return broken;
  if (b.status === "answered") {
    if (typeof b.sql !== "string" || !Array.isArray(b.rows)) return broken;
    return {
      status: "answered",
      message: b.message,
      sql: b.sql,
      rows: b.rows.filter((r): r is Record<string, unknown> => !!r && typeof r === "object"),
      log_id: typeof b.log_id === "string" ? b.log_id : null,
    };
  }
  return {
    status: b.status as AskResult["status"],
    message: isServiceMessage(b.message) ? b.message : MESSAGES.broken,
    sql: null,
    rows: null,
    log_id: typeof b.log_id === "string" ? b.log_id : null,
  };
}

/** The columns of "How I got this": every key, in the order the first row has them. */
export function rowColumns(rows: Record<string, unknown>[]): string[] {
  const seen: string[] = [];
  for (const r of rows) for (const k of Object.keys(r)) if (!seen.includes(k)) seen.push(k);
  return seen;
}

/** One value in the rows table: empty for null, plain text otherwise. */
export function cellText(v: unknown): string {
  if (v === null || v === undefined) return "";
  if (typeof v === "object") return JSON.stringify(v);
  return String(v);
}

/** Who may see what: everyone asks; admin and office see the shop's total; only admin sees Usage. */
export function canSeeTotal(role: string): boolean {
  return role === "owner" || role === "office";
}
export function canSeeUsage(role: string): boolean {
  return role === "owner";
}
