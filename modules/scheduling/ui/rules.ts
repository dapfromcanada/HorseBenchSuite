/**
 * scheduling's screen checks and words, shared by the screens and their Node tests
 * (modules/scheduling/tests/rules.test.ts). The database checks the same things again on save
 * (migration 20261207400000_scheduling_phase1), with the same words, so the screens can't be got
 * around. Messages: modules/scheduling/SPEC.md "Rules to enforce". Plain TypeScript, no imports:
 * Node runs it as is.
 */

export const MESSAGES = {
  changers: "Only an admin or office staff can change the schedule.",
  directWrite: "Use Schedule to change the schedule.",
  day: "Choose a day.",
  pastDay: "Choose today or a later day.",
  person: "Choose a person.",
  expected: "The expected time can't be less than 0.",
  otherPerson: "This person can't be scheduled.",
  jobDone: "This job is done and can't be scheduled.",
  jobCancelled: "This job is cancelled and can't be scheduled.",
  notOnSchedule: "This job isn't on the schedule.",
  doneFinal: "This job is done and can't be changed.",
  cancelledFinal: "This job is cancelled and can't be changed.",
  otherBusiness: "This record belongs to another business.",
  // Phase 2, recall (migration 20261209400000_scheduling_recall).
  notOut: "This job isn't out on a tablet.",
  recallReason: "Say why you're recalling it.",
  // Outside audit C2 (migration 20261217120000_scheduling_person_check): an agent's token.
  agent: "A person has to do this.",
  // Slice 5.1 (migration 20261219220000_scheduling_schedule_permission): an office person whose
  // 'schedule' permission an admin switched off.
  switchedOff: "You can't change the schedule. Ask an admin to turn it on for you.",
} as const;

/**
 * Who sees the whole shop's schedule (Derek, 2026-12-28, explore #3): an admin or office staff,
 * whether or not they may change it, and a tech who may. Any other tech sees only their own.
 */
export function seesWholeSchedule(role: string | null, canChange: boolean): boolean {
  return role === "owner" || role === "office" || canChange;
}

/** The Schedule's words for a week with nothing in it. Only someone who can schedule is told how. */
export function emptyWeekWords(seesAll: boolean, canChange: boolean): string {
  if (!seesAll) return "Nothing on your schedule this week.";
  return canChange ? "Nothing scheduled this week. Open a job and choose Schedule." : "Nothing scheduled this week.";
}

// ---------------------------------------------------------------- recall (Phase 2)

/** "This job is out on Tom Kowalczyk's tablet. Recall it first." (the database's words). */
export function outSentence(owner: string): string {
  return `This job is out on ${owner}'s tablet. Recall it first.`;
}
const OUT_SENTENCE = /^This job is out on .+'s tablet\. Recall it first\.$/;

/** The Recall dialog's question: "Recall job 1361 from Tom Kowalczyk's tablet?" */
export function recallQuestion(jobNumber: number, owner: string): string {
  return `Recall job ${jobNumber} from ${owner}'s tablet?`;
}

/** Recall one work order (slice 5.3): "Recall work order 2 of job 1356 from Tom Kowalczyk's tablet?". Work order 1 is the job. */
export function recallWorkOrderQuestion(workOrderNumber: number, jobNumber: number, owner: string): string {
  return workOrderNumber === 1 ? recallQuestion(jobNumber, owner) : `Recall work order ${workOrderNumber} of job ${jobNumber} from ${owner}'s tablet?`;
}

/**
 * Who does a work order, in the schedule's Person column (slice 5.4): ours is its supervisor;
 * outside work is its vendor (blank until one is picked: jobs warns "Pick the vendor for this
 * outside work."); client work is "Client".
 */
export function workOrderWho(kind: string, supervisor: string | null, vendor: string | null): string {
  if (kind === "client") return "Client";
  if (kind === "outside") return vendor ?? "";
  return supervisor ?? "";
}

/**
 * Every warning on a work order, in the schedule's words: the certification ones already start
 * "Warning: " (scheduling's own), then jobs' other warnings (jobs_work_order_warnings_v1), each
 * given the same "Warning: " in front. Warn, never block.
 */
export function allWarnings(certification: readonly string[], planning: readonly string[]): string[] {
  return [...certification, ...planning.map((m) => `Warning: ${m}`)];
}

/** The recall reason, trimmed; the problem when it is blank (the database checks it again). */
export function checkRecallReason(reason: string): { reason: string; problem: string | null } {
  const r = reason.trim();
  return { reason: r, problem: r ? null : MESSAGES.recallReason };
}

/** Time words for the expected time field. */
export const TIME_WORDS = {
  wholeNumber: "Use whole numbers of hours and minutes.",
  minutesUnder60: "Minutes must be 0 to 59.",
} as const;

/** One sentence the database may send: a person who can't do the job, or isn't active. */
const PERSON_SENTENCE = /^.+ can't do this job on [A-Z][a-z]{2} \d{1,2}, \d{4}: .+\.$/;
const NOT_ACTIVE_SENTENCE = /^.+ can't be scheduled: not an active member of this business\.$/;

/**
 * Messages the database may send back for a save here (several may come in one, separated by a
 * space, e.g. "Choose today or a later day. Jordan Price can't do this job on ..."). A message not
 * made of these is never shown as is: the screen shows its own words with an error code instead.
 */
export function isDatabaseMessage(m: string): boolean {
  const known = Object.values(MESSAGES) as string[];
  if (known.includes(m) || PERSON_SENTENCE.test(m) || NOT_ACTIVE_SENTENCE.test(m) || OUT_SENTENCE.test(m)) return true;
  // Several at once: peel the fixed messages off the front; the rest must be one known sentence.
  let rest = m;
  let peeled = false;
  for (;;) {
    const head = known.find((k) => rest.startsWith(`${k} `));
    if (!head) break;
    rest = rest.slice(head.length + 1);
    peeled = true;
  }
  return peeled && (known.includes(rest) || PERSON_SENTENCE.test(rest) || NOT_ACTIVE_SENTENCE.test(rest));
}

// ---------------------------------------------------------------- dates (no time zone shifting)

/** "2026-12-05" -> "Dec 5, 2026" (a date with no time: never shifted by time zone). */
export function dateWords(day: string | null | undefined): string {
  if (!day) return "";
  const [y, m, d] = day.split("-").map(Number);
  if (!y || !m || !d) return day;
  return new Date(Date.UTC(y, m - 1, d)).toLocaleDateString("en-CA", { month: "short", day: "numeric", year: "numeric", timeZone: "UTC" });
}

/** "2026-12-05" -> "Sat, Dec 5, 2026": a day heading on the Schedule list. */
export function dayHeading(day: string): string {
  const [y, m, d] = day.split("-").map(Number);
  if (!y || !m || !d) return day;
  const weekday = new Date(Date.UTC(y, m - 1, d)).toLocaleDateString("en-CA", { weekday: "short", timeZone: "UTC" });
  return `${weekday}, ${dateWords(day)}`;
}

/** "2026-12-05" plus n days, as "YYYY-MM-DD". */
export function addDays(day: string, n: number): string {
  const [y, m, d] = day.split("-").map(Number);
  const t = new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, (d ?? 1) + n));
  return t.toISOString().slice(0, 10);
}

/** "08:30:00" -> "8:30 AM"; null -> "". */
export function timeWords(t: string | null | undefined): string {
  if (!t) return "";
  const [h, m] = t.split(":").map(Number);
  if (h === undefined || m === undefined || Number.isNaN(h) || Number.isNaN(m)) return t;
  const hh = h % 12 === 0 ? 12 : h % 12;
  return `${hh}:${String(m).padStart(2, "0")} ${h < 12 ? "AM" : "PM"}`;
}

// ---------------------------------------------------------------- time in hours and minutes

/** 210 -> "3 h 30 min"; 60 -> "1 h"; 45 -> "45 min"; null -> "". */
export function minutesToWords(minutes: number | null | undefined): string {
  if (minutes === null || minutes === undefined) return "";
  const h = Math.floor(minutes / 60);
  const m = minutes % 60;
  if (h && m) return `${h} h ${m} min`;
  if (h) return `${h} h`;
  return `${m} min`;
}

/** Hours and minutes typed in the form -> minutes, or the problem. Both blank -> null (not given). */
export function readHoursMinutes(hours: string, minutes: string): { minutes: number | null; problem: string | null } {
  const h = hours.trim();
  const m = minutes.trim();
  if (!h && !m) return { minutes: null, problem: null };
  if ((h && !/^\d+$/.test(h)) || (m && !/^\d+$/.test(m))) return { minutes: null, problem: TIME_WORDS.wholeNumber };
  const mm = m ? Number(m) : 0;
  if (mm > 59) return { minutes: null, problem: TIME_WORDS.minutesUnder60 };
  return { minutes: (h ? Number(h) : 0) * 60 + mm, problem: null };
}

// ---------------------------------------------------------------- the Schedule form

export type ScheduleFields = { userId: string; workOn: string; startTime: string; hours: string; minutes: string };

/** One problem per field (null = fine). "today" is the shop's date, given by the screen. */
export function checkSchedule(f: ScheduleFields, today: string): Partial<Record<"userId" | "workOn" | "expected", string | null>> {
  const t = readHoursMinutes(f.hours, f.minutes);
  return {
    userId: f.userId ? null : MESSAGES.person,
    workOn: !f.workOn ? MESSAGES.day : f.workOn < today ? MESSAGES.pastDay : null,
    expected: t.problem,
  };
}

/** Someone in the form's Person list. reason is null for a person who can't when this viewer may not know why (D5). */
export type PersonChoice = { person_name: string; can_do: boolean; reason: string | null };

/** "Tom Kowalczyk", "Jordan Price: can't (missing Welding)", or without the reason "Jordan Price: can't do this job". */
export function personLabel(p: PersonChoice): string {
  if (p.can_do) return p.person_name;
  return p.reason ? `${p.person_name}: can't (${p.reason})` : `${p.person_name}: can't do this job`;
}

/** The checkbox's words: it promises a reason only when every reason is given. */
export function everyoneLabel(people: readonly PersonChoice[]): string {
  return people.some((p) => !p.can_do && !p.reason) ? "Show everyone" : "Show everyone, with the reason they can't";
}

/** Every problem in the form, in field order, for the error box on Save. */
export function problemList(problems: Partial<Record<string, string | null>>): string[] {
  return Object.values(problems).filter((p): p is string => typeof p === "string");
}

// ---------------------------------------------------------------- the Schedule list

export type ScheduleRow = {
  job_id: string;
  user_id: string;
  person_name: string | null;
  work_on: string;
  start_time: string | null;
  problems: string[];
  job_number: number;
  job_status: string;
};

/** The job's status badge on the Schedule list, as jobs shows it (green only for done). Out: amber, under way, not a problem. */
export const STATUS_BADGE: Readonly<Record<string, { tone: "done" | "todo" | "danger" | "neutral"; label: string }>> = {
  open: { tone: "todo", label: "Open" },
  scheduled: { tone: "todo", label: "Scheduled" },
  checked_out: { tone: "todo", label: "Out" },
  done: { tone: "done", label: "Done" },
  cancelled: { tone: "neutral", label: "Cancelled" },
};

/** Rows in day order (time, then job number, within a day), grouped by day. */
export function groupByDay<T extends { work_on: string; start_time: string | null; job_number: number }>(rows: readonly T[]): { day: string; rows: T[] }[] {
  const sorted = [...rows].sort(
    (a, b) =>
      a.work_on.localeCompare(b.work_on) ||
      (a.start_time ?? "99").localeCompare(b.start_time ?? "99") ||
      a.job_number - b.job_number,
  );
  const out: { day: string; rows: T[] }[] = [];
  for (const r of sorted) {
    const last = out[out.length - 1];
    if (last && last.day === r.work_on) last.rows.push(r);
    else out.push({ day: r.work_on, rows: [r] });
  }
  return out;
}

/** The list's filters: a person (or everyone), a date range, and "problems only". */
export function filterRows<T extends { user_id: string; work_on: string; problems: string[] }>(
  rows: readonly T[],
  f: { userId: string; from: string; to: string; problemsOnly: boolean },
): T[] {
  return rows.filter(
    (r) =>
      (!f.userId || r.user_id === f.userId) &&
      (!f.from || r.work_on >= f.from) &&
      (!f.to || r.work_on <= f.to) &&
      (!f.problemsOnly || r.problems.length > 0),
  );
}

/** A problem phrase as a sentence for the screen: "missing Welding" -> "Missing Welding." */
export function problemSentence(p: string): string {
  const s = p.charAt(0).toUpperCase() + p.slice(1);
  return s.endsWith(".") ? s : `${s}.`;
}

/**
 * Keeps only the newest of loads that overlap. Call the result as a load starts; it gives back a
 * check to call when the answer arrives, true only if no newer load started since. The Schedule
 * uses it so an older week that answers last can't replace the week on show.
 */
export function newestOnly(): () => () => boolean {
  let latest = 0;
  return () => {
    const mine = ++latest;
    return () => mine === latest;
  };
}

/**
 * Says whether there is something new to load: true the first time a value is asked, and whenever it
 * differs from the last one (shown: what is on show already). An effect that React runs twice for
 * the same value (StrictMode, on the development server) then loads once (audit D8).
 */
export function onlyNew<T>(...shown: [T?]): (value: T) => boolean {
  let known = shown.length > 0;
  let last = shown[0];
  return (value) => {
    if (known && Object.is(last, value)) return false;
    known = true;
    last = value;
    return true;
  };
}
