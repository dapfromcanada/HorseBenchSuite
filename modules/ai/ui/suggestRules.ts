/**
 * Suggest techs: the panel's words and checks (modules/ai/SPEC.md "Phase 4, part 2", Screens),
 * shared by SuggestTechs.tsx and its Node tests (modules/ai/tests/suggestRules.test.ts). The
 * service and the database check everything again. Plain TypeScript, no imports.
 */

/** The SPEC's and the database's words, word for word. */
export const SUGGEST_MESSAGES = {
  stale: "This suggestion is out of date. Press Suggest techs again.",
  decided: "This suggestion was already decided.",
  office: "Only an admin or office staff can change the schedule.",
  noApprove: "You can't approve AI suggestions. Ask an admin to turn it on for you.", // slice 5.1, waiting for the overseer's OK
  noSchedule: "You can't change the schedule. Ask an admin to turn it on for you.", // slice 5.1, waiting for the overseer's OK
  person: "A person has to do this.",
  broken: "AI help isn't working right now. Try again later.",
  signIn: "Sign in to your business first.",
  aiOff: "AI help isn't turned on for this business.",
  offline: "Asking needs a connection.",
  tooFast: "You're asking too fast. Wait a minute, then try again.", // approved by Derek 2026-12-18
} as const;

/** The panel's words (SPEC words, plus new ones waiting for Derek's OK with the screenshots). */
export const SUGGEST_WORDS = {
  button: "Suggest techs", // SPEC
  suggesting: "Suggesting...",
  approve: "Approve",
  skip: "Skip",
  approveAll: "Approve all", // SPEC
  scheduleAll: "Schedule all", // the confirm button
  colJob: "Job",
  colPerson: "Person",
  colDay: "Day",
  colStart: "Start",
  colReason: "Reason",
  colActions: "Actions",
  approved: "Approved",
  skipped: "Skipped",
  stale: "Out of date",
  proposed: "Suggested",
  cancel: "Cancel",
} as const;

/** "Schedule all 12?" (SPEC). */
export function approveAllQuestion(n: number): string {
  return `Schedule all ${n}?`;
}

/** "10 scheduled. 2 were out of date and were left for you to check." (SPEC). */
export function approveAllResult(scheduled: number, stale: number): string {
  let text = `${scheduled} scheduled.`;
  if (stale > 0) {
    text += stale === 1
      ? " 1 was out of date and was left for you to check."
      : ` ${stale} were out of date and were left for you to check.`;
  }
  return text;
}

/** A suggestion's badge: always colour, icon and word (GUI_Standards §2). */
export function suggestionBadge(status: string): { tone: "done" | "todo" | "danger" | "neutral"; label: string } {
  switch (status) {
    case "approved":
      return { tone: "done", label: SUGGEST_WORDS.approved };
    case "stale":
      return { tone: "danger", label: SUGGEST_WORDS.stale };
    case "skipped":
      return { tone: "neutral", label: SUGGEST_WORDS.skipped };
    default:
      return { tone: "todo", label: SUGGEST_WORDS.proposed };
  }
}

/** Who sees the button: admin or office, with AI on. Techs never. */
export function canSuggest(role: string, aiOn: boolean): boolean {
  return aiOn && (role === "owner" || role === "office");
}

/** "08:00:00" -> "08:00". */
export function hhmm(t: string | null): string {
  return t ? t.slice(0, 5) : "";
}

/** The fields the Suggest techs list sorts on. */
export type SuggestionOrderKey = {
  id: string;
  work_on: string;
  start_time: string | null;
  job_number: number | null;
  person_name: string | null;
};

function compareText(a: string | null, b: string | null): number {
  const x = a ?? "";
  const y = b ?? "";
  return x < y ? -1 : x > y ? 1 : 0;
}

/**
 * The list's order: day, then start time, then job number, then person, then the suggestion's
 * id, so two suggestions never swap places between loads (AUDIT_LOG P5-8). A missing value
 * sorts first.
 */
export function orderSuggestions<T extends SuggestionOrderKey>(rows: readonly T[]): T[] {
  return [...rows].sort(
    (a, b) =>
      compareText(a.work_on, b.work_on) ||
      compareText(a.start_time, b.start_time) ||
      (a.job_number ?? -1) - (b.job_number ?? -1) ||
      compareText(a.person_name, b.person_name) ||
      compareText(a.id, b.id),
  );
}

/** What the service answers (POST /suggest). */
export type SuggestReply = {
  status: "suggested" | "over_allowance" | "error" | "not_asked";
  message: string;
  agent_log_id: string | null;
  saved: number;
  dropped: number;
  open_jobs: number;
  no_one_free: number;
};

const ALLOWANCE = /^Your shop has used this month's AI allowance\. It resets on [A-Z][a-z]+ \d{1,2}\. Your admin can see the usage\.$/;
const COUNT = /^\d+ suggestions? for \d+ open jobs?\.( \d+ jobs? (has|have) no certified person free in the next 10 work days\.)?$/;

/** Words the service may say; anything else is shown as "not working". */
export function isSuggestMessage(text: string): boolean {
  return (Object.values(SUGGEST_MESSAGES) as string[]).includes(text) || ALLOWANCE.test(text) || COUNT.test(text);
}

/** Reads the service's reply; anything it doesn't recognise becomes the "not working" message. */
export function readSuggestReply(body: unknown): SuggestReply {
  const broken: SuggestReply = {
    status: "error", message: SUGGEST_MESSAGES.broken, agent_log_id: null,
    saved: 0, dropped: 0, open_jobs: 0, no_one_free: 0,
  };
  if (!body || typeof body !== "object") return broken;
  const b = body as Record<string, unknown>;
  const statuses = ["suggested", "over_allowance", "error", "not_asked"];
  if (typeof b.status !== "string" || !statuses.includes(b.status) || typeof b.message !== "string") return broken;
  const n = (v: unknown) => (typeof v === "number" && Number.isInteger(v) && v >= 0 ? v : 0);
  const reply: SuggestReply = {
    status: b.status as SuggestReply["status"],
    message: isSuggestMessage(b.message) ? b.message : SUGGEST_MESSAGES.broken,
    agent_log_id: typeof b.agent_log_id === "string" ? b.agent_log_id : null,
    saved: n(b.saved), dropped: n(b.dropped), open_jobs: n(b.open_jobs), no_one_free: n(b.no_one_free),
  };
  if (reply.status === "suggested" && !reply.agent_log_id) return broken;
  return reply;
}
