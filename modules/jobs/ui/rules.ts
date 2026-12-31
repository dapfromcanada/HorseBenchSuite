/**
 * jobs' screen checks and words, shared by the screens and their Node tests
 * (modules/jobs/tests/rules.test.ts). The database checks the same things again on save
 * (migrations 20261207300000_jobs_phase1 and 20261207300200_jobs_slice_h), with the same words, so the screens can't be got around.
 * Messages: modules/jobs/SPEC.md "Rules to enforce". Plain TypeScript, no imports: Node runs it as is.
 */

export const MESSAGES = {
  changers: "Only an admin or office staff can change jobs.",
  /** Outside audit C2: an agent's token (the hbs_agent mark) can't change anything here. */
  person: "A person has to do this.",
  customer: "Choose a customer.",
  site: "Choose a site.",
  jobType: "Choose a job type.",
  description: "Add a description.",
  numbersAutomatic: "Job numbers are given automatically.",
  statusByFunction: "Use Mark done, Schedule or Cancel to change a job's status.",
  done: "This job is done and can't be changed.",
  cancelled: "This job is cancelled and can't be changed.",
  scheduledCancel: "Take this job off the schedule before cancelling it.",
  firstType: "Add a job type first.",
  firstNumber: "Choose your first job number in Setup.",
  name: "Add a name.",
  usualTime: "The usual time can't be less than 0.",
  noDelete: "Jobs can't be deleted. Cancel it instead.",
  noTypeDelete: "Job types can't be deleted. Archive it instead.",
  numberTooLow: "The first job number must be 1 or more.",
  otherBusiness: "This record belongs to another business.",
  // slice (h): mark scheduled, unscheduled and done
  scheduleFirst: "Schedule this job before marking it done.",
  timeWorked: "Add the time worked.",
  doneDate: "Choose the done date.",
  futureDone: "The done date can't be in the future.",
  whoMarksDone: "Only the person assigned, an admin or office staff can mark this job done.",
  noValidAssignment: "This job has no valid assignment, so it can't be scheduled.",
  takeOffFirst: "Take the job off the schedule first.",
  // scheduling's words (modules/scheduling/SPEC.md), for Take off schedule and Cancel on a scheduled job.
  scheduleChangers: "Only an admin or office staff can change the schedule.",
  // customers_check_place's words (modules/customers/SPEC.md), shown as the database sends them.
  siteNotCustomers: "That site isn't one of this customer's.",
  machineNotAtSite: "That equipment isn't at this site.",
  // Phase 2 (SPEC "Rules to enforce", Phase 2): field work, review and recall.
  noReview: "This check-in doesn't need review.",
  reviewedAlready: "This check-in is already reviewed.",
  onlyScheduledOut: "Only a scheduled job can be taken out.",
  onlyAssignedOut: "Only the person assigned to this job can take it out.",
  noDevice: "This device has no id. Reload the app and try again.",
  notOut: "This job isn't out on a tablet.",
  recallWhy: "Say why you're recalling it.",
  // jobs_check_in's refusals; the tablet checks them first (shell's store imports these two).
  minutesOver0: "Each time entry needs more than 0 minutes.",
  noteEmpty: "A note can't be empty.",
} as const;

/**
 * The field screens' own words (SPEC Phase 2 "Rules to enforce" and "The tablet"). The phone rule
 * is a screen rule, not a database one: the database can't tell a phone from a tablet.
 */
export const FIELD_WORDS = {
  useTablet: "Use a tablet to take a job out. On a phone, mark it done online.",
} as const;

/** Time worked and usual time: whole hours and minutes in the form, minutes in the database. */
export const TIME_WORDS = {
  wholeNumber: "Use whole numbers of hours and minutes.",
  // Explore #13 (overseer 2026-12-27): -2 is a whole number, so a minus sign gets its own words.
  notNegative: "Hours and minutes must be 0 or more.",
  minutesUnder60: "Minutes must be 0 to 59.",
} as const;

/**
 * Messages the database may send back for a save here. A message not on this list is never shown
 * as is: the screen shows its own "couldn't save" words with an error code instead.
 */
export function isDatabaseMessage(m: string): boolean {
  return (
    (Object.values(MESSAGES) as string[]).includes(m) ||
    /^There's already a job type called .+$/.test(m) ||
    /^This job type already needs .+\.$/.test(m) ||
    /^Job numbers already go up to \d+\. Choose a number above \d+\.$/.test(m) ||
    /^.+ is archived\. Bring it back first\.$/.test(m) ||
    /^.+ This job can't be marked done for that day\.$/.test(m) ||
    /^This job is out on .+'s tablet\. Recall it first\.$/.test(m) ||
    /^This job is already out on .+'s tablet\.$/.test(m) ||
    /^.+ can't do this job on .+$/.test(m) ||
    /^.+ would have more than 24 hours on .+\.$/.test(m) ||
    // Parts (Phase 3): inventory's own sentences, also the offline store's for the tablet's Parts tab.
    m === PART_WORDS.moreThan0 ||
    m === PART_WORDS.notThisBusiness ||
    m === PART_WORDS.turnedOff ||
    /^.+ is counted in whole units\.$/.test(m) ||
    // Slice 5.1 refusals and slice 5.2 work orders (the database's own words).
    (Object.values(SWITCH_WORDS) as string[]).includes(m) ||
    (Object.values(WORK_ORDER_WORDS) as string[]).includes(m) ||
    /^Work order \d+, .+, isn't done yet\. Mark it done or cancel it first\.$/.test(m) ||
    /^Work orders [\d, ]+ and \d+ aren't done yet\. Mark them done or cancel them first\.$/.test(m) ||
    /^This work order already needs .+\.$/.test(m) ||
    // Slice 5.4: planning (the database's own words, migration 20261221100000_jobs_planning.sql).
    (Object.values(PLAN_WORDS) as string[]).includes(m) ||
    // Slice 5.4 part 2: vendors (migration 20261221120000_jobs_vendors.sql; customers' check).
    (Object.values(VENDOR_WORDS) as string[]).includes(m) ||
    /^WO \d+ already waits for WO \d+, so WO \d+ can't wait for WO \d+\.$/.test(m) ||
    /^WO \d+ already waits for WO \d+\.$/.test(m) ||
    /^.+ already covers WO \d+\.$/.test(m) ||
    /^This job is (done|cancelled) and can't be changed\.$/.test(m)
  );
}

/** Slice 5.4: kinds, waits-for, permits and documents (the database's words). */
export const PLAN_WORDS = {
  kind: "Pick ours, outside or client.",
  crewFirst: "Take the crew off this work order first.",
  hasTime: "This work order has time on it, so it stays ours.",
  notOnTablets: "Outside and client work orders aren't done on our tablets. Mark it done here.",
  notItself: "A work order can't wait for itself.",
  sameJob: "A work order can only wait for work orders of the same job.",
  permitKind: "Add what kind of permit this is.",
  /** Second exploratory pass #5 (2026-12-31): the database's limit too (20261231140000). */
  permitKindLong: "Keep the permit name to 60 characters or fewer.",
  permitStatus: "Pick needed, applied or approved.",
  cost: "The cost can't be less than 0.",
  permitDates: "The permit's end date can't be before its start date.",
  permitWorkOrder: "That work order isn't on this permit's job.",
  documentKind: "Pick what kind of document this is.",
  documentFile: "Only PDF, JPG or PNG files can be added, up to 20 MB.",
  documentUpload: "The file didn't upload. Try again.",
} as const;

/** Slice 5.4 part 2: the vendor refusals the screens show as the database sends them. */
export const VENDOR_WORDS = {
  outsideOnly: "Only outside work orders have a vendor.",
  seeCost: "You can't see costs. Ask an admin to turn it on for you.",
  notThisBusiness: "That vendor isn't in your business.",
} as const;

/** Slice 5.4: the screens' own checks before they send anything. */
export const DOCUMENT_WORDS = {
  pickFile: "Pick a file to add.",
  dollars: "Use a dollar amount, e.g. 350 or 350.00.",
  /** The tablet, a file not kept yet and no signal (shell's store throws the same sentence). */
  noSignal: "This document can't be opened without signal yet. Try again when you have signal.",
  /** The tablet, a file kept on it: opens with no signal. */
  onTablet: "On tablet",
} as const;

/** The three kinds of work order, as the screens name them. */
export const KIND_LABELS = { ours: "Ours", outside: "Outside", client: "Client" } as Record<string, string> & { ours: string; outside: string; client: string };

/** Slice 5.1: an office person with a switch turned off (the database's words). */
export const SWITCH_WORDS = {
  jobsOff: "You can't change jobs. Ask an admin to turn it on for you.",
  markOthersOff: "You can't mark other people's jobs done. Ask an admin to turn it on for you.",
  scheduleOff: "You can't change the schedule. Ask an admin to turn it on for you.",
} as const;

/** Slice 5.2: work orders (the database's words, migration 20261220101500_jobs_work_orders.sql). */
export const WORK_ORDER_WORDS = {
  title: "Add a title.",
  expected: "The expected time can't be less than 0.",
  done: "This work order is done and can't be changed.",
  cancelled: "This work order is cancelled and can't be changed.",
  statusByFunction: "Use Mark done or Cancel to change a work order's status.",
  numbersAutomatic: "Work order numbers are given automatically.",
  removeOpenOnly: "Only an open work order can be removed. Cancel it instead.",
  last: "This is the job's last work order. Cancel the job instead.",
  lastOpenDone: "This is the job's last open work order. Use Mark done on the job.",
  lastOpenCancel: "This is the job's last open work order. Cancel the job instead.",
  scheduledCancel: "Take this work order off the schedule before cancelling it.",
  settingAdmin: "You can't change the work orders setting. Only an admin can.",
} as const;

/**
 * Supervisor and crew on the Work order page (slice 5.2 gap, overseer 2026-12-23). The words on
 * the page; the refusals are scheduling's own (scheduling_set_supervisor, _add_crew, _remove_person).
 */
export const CREW_WORDS = {
  heading: "Supervisor and crew",
  nobody: "Nobody yet",
  noCrew: "No crew yet.",
  supervisor: "Supervisor",
  setSupervisor: "Set supervisor",
  changeSupervisor: "Change supervisor",
  removeSupervisor: "Remove supervisor",
  addPerson: "Add person",
  addToCrew: "Add to crew",
  remove: "Remove",
  choose: "Choose a person",
  saving: "Saving…",
  saved: "Saved.",
  workOrderOne: "Work order 1's supervisor is the job's assignment. Change it with Schedule or Move on the Job page.",
  pickFirst: "Choose a person first.",
} as const;

/** A refusal from scheduling's three functions that the page shows as it comes. */
export function isCrewMessage(m: string): boolean {
  return (
    isDatabaseMessage(m) ||
    [
      "Only an admin or office staff can change the schedule.",
      "This record belongs to another business.",
      "Choose today or a later day.",
      "This person can't be scheduled.",
      "This person isn't on this work order.",
      "This job isn't on the schedule.",
      "Use Schedule to change the schedule.",
      "Outside and client work orders aren't done on our tablets. Mark it done here.",
    ].includes(m) ||
    /^This work order is \w+ and can't be changed\.$/.test(m) ||
    /^This (job|work order) is out on .+'s tablet\. Recall it first\.$/.test(m) ||
    /^.+ can't be scheduled: not an active member of this business\.$/.test(m) ||
    /^.+ is already on this work order\.$/.test(m)
  );
}

/** A work order's status badge: the same words and colours as a job's. */
export function workOrderBadge(status: string): { tone: BadgeTone; label: string } {
  return statusBadge(status);
}

/** "Work order 2" */
export function workOrderName(n: number): string {
  return `Work order ${n}`;
}

/** The Job page's line, "Out on Tom Kowalczyk's tablet since Dec 9, 2026" (SPEC "Screens (office)"). */
export function outWords(personName: string, sinceDay: string): string {
  return `Out on ${personName}'s tablet since ${sinceDay}`;
}

/**
 * A job that is out (X9 wording fix 5, Derek 2026-12-18): what Edit and Mark done show instead of
 * the form, in the database's own words (jobs_out_message, migration 20261209300000_jobs_phase2).
 */
export function outMessage(personName: string | null | undefined): string {
  return personName ? `This job is out on ${personName}'s tablet. Recall it first.` : "This job is out on a tablet. Recall it first.";
}

/** The tablet's line for a job the office recalled (overseer's slice (j) note, SPEC "The tablet"). */
export function recalledWords(reason: string | null): string {
  return `Recalled by the office: ${reason ?? ""}`;
}

/** scheduling's Recall dialog title (modules/scheduling/SPEC.md "Screens"). */
export function recallTitle(jobNumber: number, personName: string): string {
  return `Recall job ${jobNumber} from ${personName}'s tablet?`;
}

export type JobStatus = "open" | "scheduled" | "checked_out" | "done" | "cancelled";
export type BadgeTone = "done" | "todo" | "danger" | "neutral";

/** The status badge: green only for done; cancelled is put away, not a problem. */
export const STATUS_BADGE: Readonly<Record<JobStatus, { tone: BadgeTone; label: string }>> = {
  open: { tone: "todo", label: "Open" },
  scheduled: { tone: "todo", label: "Scheduled" },
  checked_out: { tone: "todo", label: "Out" },
  done: { tone: "done", label: "Done" },
  cancelled: { tone: "neutral", label: "Cancelled" },
};

export function statusBadge(status: string): { tone: BadgeTone; label: string } {
  return STATUS_BADGE[status as JobStatus] ?? { tone: "danger", label: status };
}

/** A job can be edited while it is open or scheduled; done and cancelled are final (Phase 1). */
export function finalWords(status: string): string | null {
  if (status === "done") return MESSAGES.done;
  if (status === "cancelled") return MESSAGES.cancelled;
  return null;
}

/** 210 -> "3 h 30 min"; 60 -> "1 h"; 45 -> "45 min"; null -> "". */
export function minutesToWords(minutes: number | null | undefined): string {
  if (minutes === null || minutes === undefined) return "";
  const h = Math.floor(minutes / 60);
  const m = minutes % 60;
  if (h && m) return `${h} h ${m} min`;
  if (h) return `${h} h`;
  return `${m} min`;
}

/** 210 -> { hours: "3", minutes: "30" }; null -> both blank. */
export function splitMinutes(minutes: number | null | undefined): { hours: string; minutes: string } {
  if (minutes === null || minutes === undefined) return { hours: "", minutes: "" };
  return { hours: String(Math.floor(minutes / 60)), minutes: String(minutes % 60) };
}

/**
 * Hours and minutes typed in the form -> minutes, or the problem. Both blank -> null (no time).
 * One blank counts as 0.
 */
export function readHoursMinutes(hours: string, minutes: string): { minutes: number | null; problem: string | null } {
  const h = hours.trim();
  const m = minutes.trim();
  if (!h && !m) return { minutes: null, problem: null };
  if (/^-\d+$/.test(h) || /^-\d+$/.test(m)) return { minutes: null, problem: TIME_WORDS.notNegative };
  if ((h && !/^\d+$/.test(h)) || (m && !/^\d+$/.test(m))) return { minutes: null, problem: TIME_WORDS.wholeNumber };
  const hh = h ? Number(h) : 0;
  const mm = m ? Number(m) : 0;
  if (mm > 59) return { minutes: null, problem: TIME_WORDS.minutesUnder60 };
  return { minutes: hh * 60 + mm, problem: null };
}

// ---------------------------------------------------------------- the Job form

export type JobFields = {
  customerId: string;
  siteId: string;
  equipmentId: string;
  jobTypeId: string;
  description: string;
  dueOn: string;
};

export const EMPTY_JOB: JobFields = { customerId: "", siteId: "", equipmentId: "", jobTypeId: "", description: "", dueOn: "" };

/** One problem per field (null = fine), in the database's order. Machine and due date are optional. */
export function checkJob(j: JobFields): Partial<Record<keyof JobFields, string | null>> {
  return {
    customerId: j.customerId ? null : MESSAGES.customer,
    siteId: j.siteId ? null : MESSAGES.site,
    jobTypeId: j.jobTypeId ? null : MESSAGES.jobType,
    description: j.description.trim() ? null : MESSAGES.description,
  };
}

/** Every problem in a form, in field order, for the error box on Save. */
export function problemList<T extends string>(problems: Partial<Record<T, string | null>>): string[] {
  return Object.values(problems).filter((p): p is string => typeof p === "string");
}

/** The row the form saves: blank machine and due date are empty (null), the description trimmed. */
export function jobRow(j: JobFields) {
  return {
    customer_id: j.customerId,
    site_id: j.siteId,
    equipment_id: j.equipmentId || null,
    job_type_id: j.jobTypeId,
    description: j.description.trim(),
    due_on: j.dueOn || null,
  };
}

// ---------------------------------------------------------------- the Jobs list's search

/** Search by job number, customer or machine (name or serial); every word must match. */
export function matchesSearch(row: { number: number; customer: string; machine: string; serial: string }, search: string): boolean {
  const words = search.trim().toLowerCase().split(/\s+/).filter(Boolean);
  if (!words.length) return true;
  const text = [String(row.number), row.customer, row.machine, row.serial].join("\n").toLowerCase();
  return words.every((w) => text.includes(w));
}

// ---------------------------------------------------------------- job types and the next number

/** "Inspection" is taken by "inspection" too, archived or not (as the database). */
export function checkJobTypeName(name: string, others: ReadonlyArray<{ name: string }>): string | null {
  const n = name.trim();
  if (!n) return MESSAGES.name;
  const same = others.find((o) => o.name.toLowerCase() === n.toLowerCase());
  if (same) return `There's already a job type called ${same.name}${same.name.endsWith(".") ? "" : "."}`;
  return null;
}

/** The first job number: a whole number, 1 or more, above any number already given. */
export function checkNextNumber(value: string, highestGiven: number | null): string | null {
  const v = value.trim();
  if (!/^\d+$/.test(v) || Number(v) < 1) return MESSAGES.numberTooLow;
  if (highestGiven !== null && Number(v) <= highestGiven) {
    return `Job numbers already go up to ${highestGiven}. Choose a number above ${highestGiven}.`;
  }
  return null;
}

// ---------------------------------------------------------------- Mark done (slice h)

/**
 * Today in the shop's own time zone ("2026-12-05"), never the computer's or UTC's (finding #54):
 * from 7 PM to midnight in Toronto, UTC is already tomorrow. timeZone comes from
 * foundation_client_v1.time_zone; the database checks the same with foundation_client_today().
 */
export function todayIn(timeZone: string, now: Date = new Date()): string {
  const parts = new Intl.DateTimeFormat("en-CA", { timeZone, year: "numeric", month: "2-digit", day: "2-digit" }).formatToParts(now);
  const get = (t: string) => parts.find((p) => p.type === t)?.value ?? "";
  return `${get("year")}-${get("month")}-${get("day")}`;
}

export type MarkDoneFields = { doneOn: string; hours: string; minutes: string };

/** The Mark done form's checks, in field order (the database checks them again, then the certs). */
export function checkMarkDone(f: MarkDoneFields, today: string): { doneOn: string | null; time: string | null; minutes: number | null } {
  const doneOn = !f.doneOn ? MESSAGES.doneDate : f.doneOn > today ? MESSAGES.futureDone : null;
  const t = readHoursMinutes(f.hours, f.minutes);
  const time = t.problem ?? (t.minutes === null ? MESSAGES.timeWorked : null);
  return { doneOn, time, minutes: t.minutes };
}

// ---------------------------------------------------------------- the tablet (Phase 2, slice j)

/** The offline banner's line (SPEC "The tablet": "Offline · 1 job not synced"). */
export function bannerWords(s: { online: boolean; syncing: boolean; unsynced: number }): string {
  const where = s.online ? "Online" : "Offline";
  if (s.online && s.syncing) return "Online · Syncing…";
  if (s.unsynced === 0) return `${where} · All synced`;
  return `${where} · ${s.unsynced} ${s.unsynced === 1 ? "job" : "jobs"} not synced`;
}

/** Add time on the tablet: hours and minutes -> minutes, more than 0 (jobs_check_in's rule). */
export function checkAddTime(hours: string, minutes: string): { minutes: number | null; problem: string | null } {
  const t = readHoursMinutes(hours, minutes);
  if (t.problem) return t;
  if (t.minutes === null || t.minutes <= 0) return { minutes: null, problem: MESSAGES.minutesOver0 };
  return t;
}

/** The Jobs list's paging (E17): 50 rows a page. */
export const PAGE_SIZE = 50;
export type PageShown = { page: number; pages: number; from: number; to: number };

/** Which rows a page shows; a page past the end (the list got shorter) shows the last one. */
export function pageOf(total: number, page: number, size = PAGE_SIZE): PageShown {
  const pages = Math.max(1, Math.ceil(total / size));
  const p = Math.min(Math.max(0, Math.trunc(page)), pages - 1);
  return { page: p, pages, from: p * size, to: Math.min(total, (p + 1) * size) };
}

/** The Jobs list's words beyond its rows. myJobsOnError: under the error when the list can't load
 *  (shell's request E5: work already on the tablet is still in My jobs). */
export const LIST_WORDS = {
  myJobsOnError: "Jobs already on this tablet are in My jobs.",
} as const;

/** "Jobs 1–50 of 362". */
export function pageWords(s: PageShown, total: number): string {
  return `Jobs ${total === 0 ? 0 : s.from + 1}–${s.to} of ${total}`;
}

/** At most 24 hours per person per day (E3; jobs_day_minutes in the database). */
export const DAY_MINUTES = 24 * 60;

/** The database's sentence: "Tom Kowalczyk would have more than 24 hours on Dec 12, 2026." */
export function dayLimitWords(personName: string, dayWords: string): string {
  return `${personName} would have more than 24 hours on ${dayWords}.`;
}

/**
 * Add time on the tablet: would the person's time on `day` go over 24 hours? `entries` is every
 * time entry on this device for this person (all their jobs here); entries with no day don't
 * count. The database checks again at check-in, with what already landed.
 */
export function overDay(entries: { work_on: string | null; minutes: number }[], day: string, adding: number): boolean {
  const already = entries.filter((e) => e.work_on === day).reduce((n, e) => n + e.minutes, 0);
  return already + adding > DAY_MINUTES;
}

/**
 * Click-through pass 3: a tech reads only their own person row (own only, Derek 2026-12-12, audit
 * C3), so scheduling_assignment_v1 gives a tech no name, and a "not an active member" problem, for
 * anyone else. The screens show OTHER_PERSON for the name and no problems for a person they can't
 * read (they can't know); a person they can read keeps their name and real problems.
 * Slice 5.9 (Derek 2026-12-23): a tech sees the person's name, from foundation_person_name_v1 (names
 * only, own shop only), passed in as `names` by user id. OTHER_PERSON stays only for a person not in
 * it (none in practice). Their problems still don't show: the tech can't read that person's row.
 */
export const OTHER_PERSON = "Someone else";
export function readableAssignment<T extends { user_id: string; person_name: string | null; problems: string[] | null }>(
  a: T,
  names?: ReadonlyMap<string, string>,
): Omit<T, "person_name"> & { person_name: string; personHidden: boolean } {
  return a.person_name === null
    ? { ...a, person_name: names?.get(a.user_id) ?? OTHER_PERSON, problems: [], personHidden: true }
    : { ...a, person_name: a.person_name, personHidden: false };
}

/**
 * What the tablet's old job page says once the server answered its check-in. A recalled job's work
 * (jobs_check_in's problem "This job was recalled on … before this work arrived.") says the work
 * was sent, since the job is back in My jobs (overseer approved, pass 3); others: checkedInWords.
 */
export function checkInAnswerWords(
  jobNumber: number,
  outcome: "applied" | "needs_review",
  problems: string[],
  wo?: CheckedInWorkOrder | "unknown",
): string {
  return problems.some((p) => /^This job was recalled on .+ before this work arrived\.$/.test(p))
    ? `Your work on job ${jobNumber} was sent. The office will review it.`
    : checkedInWords(jobNumber, outcome, wo);
}

/**
 * Explore #10 (overseer 2026-12-27): the work order a check-in was for, read once it landed.
 * several: the job has more than one work order (not cancelled); more: how many of the others are
 * still open or scheduled.
 */
export type CheckedInWorkOrder = { number: number; more: number; several: boolean };

/**
 * E14: the tablet's job page after its check-in landed (the job has left the tablet; the server's
 * answer is kept for the screen). Explore #10: on a job with several work orders it names the work
 * order and how many are left ("Work order 1 is checked in. 2 more on this job."); "unknown" (not
 * read yet, or no signal) says "Your work on job N was checked in.", true either way. With no work
 * order given: the E14 words, as before.
 */
export function checkedInWords(jobNumber: number, outcome: "applied" | "needs_review", wo?: CheckedInWorkOrder | "unknown"): string {
  const review = outcome === "applied" ? "" : " The office will review it.";
  if (wo === "unknown") return `Your work on job ${jobNumber} was checked in.${review}`;
  if (!wo || !wo.several) return `Job ${jobNumber} was checked in.${review}`;
  const more = wo.more > 0 ? ` ${wo.more} more on this job.` : "";
  return `Work order ${wo.number} is checked in.${more}${review}`;
}

/** Explore #10: the tablet's Finish question. A work order (work orders on) is named; else the job. */
export function finishTitle(jobNumber: number, workOrderNumber: number | null | undefined): string {
  return workOrderNumber ? `Finish work order ${workOrderNumber} of job ${jobNumber}?` : `Finish job ${jobNumber}?`;
}

/** Explore #2: money's Invoice fact on the Job page: office, money on, and "Make invoices" ('billing'). */
export function showInvoiceFact(a: { isOffice: boolean; moneyOn: boolean; canBill: boolean }): boolean {
  return a.isOffice && a.moneyOn && a.canBill;
}

/** Explore #12: a start time one way, "9:00 AM" ("09:00:00" from the database). */
export function clockWords(time: string): string {
  const [hh, mm] = time.split(":");
  const h = Number(hh);
  const h12 = h % 12 === 0 ? 12 : h % 12;
  return `${h12}:${(mm ?? "00").padStart(2, "0")} ${h < 12 ? "AM" : "PM"}`;
}

/** Add note on the tablet: not empty (jobs_check_in's rule). */
export function checkAddNote(body: string): string | null {
  return body.trim() ? null : MESSAGES.noteEmpty;
}

/** Finish job's done day: given, not in the future (the shop's today). */
export function checkFinish(doneOn: string, today: string): string | null {
  if (!doneOn) return MESSAGES.doneDate;
  if (doneOn > today) return MESSAGES.futureDone;
  return null;
}

// ---------------------------------------------------------------- Photos on the tablet (audit C4)

/** Derek, 2026-12-12 (outside audit C4): job photos are pictures only, at most 10 MB each. */
export const PHOTO_WORDS = {
  notAllowed: "Only photos can be added (JPEG, PNG, HEIC or WebP), up to 10 MB.",
} as const;
/** The job-photos bucket's own limit (migration 20261212171200): 10 x 1024 x 1024 bytes. */
export const PHOTO_MAX_BYTES = 10 * 1024 * 1024;
const PHOTO_TYPES = ["image/jpeg", "image/png", "image/heic", "image/webp"];
const PHOTO_ENDINGS = /\.(jpe?g|png|heic|webp)$/i;

/**
 * Checked before a photo is saved on the tablet: a picture the bucket takes (JPEG, PNG, HEIC or
 * WebP) and at most 10 MB. Some devices give a HEIC photo no type, so with no type the file's
 * ending counts; a type that isn't one of the four is refused whatever the ending says.
 */
export function checkPhoto(file: { type: string; size: number; name?: string }): string | null {
  const type = file.type.toLowerCase();
  const picture = type ? PHOTO_TYPES.includes(type) : PHOTO_ENDINGS.test(file.name ?? "");
  if (!picture || file.size <= 0 || file.size > PHOTO_MAX_BYTES) return PHOTO_WORDS.notAllowed;
  return null;
}
// ---------------------------------------------------------------- Parts on the tablet (Phase 3)

/**
 * The tablet's Parts tab (jobs SPEC Phase 3; inventory SPEC "Tablet piece"). "Parts", "Used" and
 * "Add part" are the SPEC's words. moreThan0, wholeUnits and notThisBusiness are inventory's
 * database sentences. The rest are new and go to Derek with slice (l): onJob, usedWords, none,
 * the "Part" field and the "Save" button.
 */
export const PART_WORDS = {
  moreThan0: "Enter more than 0.",
  notThisBusiness: "That part isn't in this business.",
  turnedOff: "Parts isn't turned on for this business.",
  none: "No parts on this job.",
} as const;

/** inventory's units; any other text is shown as it comes (the packet types it as a string). */
export type PartUnit = "each" | "L" | "m" | "kg" | (string & {});
export type PacketParts = {
  allocated: { item_id: string; part_number: string; name: string; unit: PartUnit; qty: number }[];
  list: { item_id: string; part_number: string; name: string; unit: PartUnit; category: string | null; barcode: string | null }[];
};
export type PartUsed = { id: string; item_id: string; qty: number };
export type PartRow = { item_id: string; part_number: string; name: string; unit: PartUnit; onJob: number | null; used: number | null };

/** "SK-220 is counted in whole units." (inventory's sentence). */
export function wholeUnitsWords(partNumber: string): string {
  return `${partNumber} is counted in whole units.`;
}

/** 1 for an "each" part; "4 L", "2.5 m" otherwise. */
export function qtyWords(qty: number, unit: PartUnit): string {
  const n = Number.isInteger(qty) ? String(qty) : String(Number(qty.toFixed(3)));
  return unit === "each" ? n : `${n} ${unit}`;
}

/**
 * "1 on this job", "4 L on this job": what the office put on the job. Explore #10: on a work
 * order's packet (work orders on) "3 on this work order".
 */
export function onJobWords(qty: number, unit: PartUnit, workOrder = false): string {
  return `${qtyWords(qty, unit)} on this ${workOrder ? "work order" : "job"}`;
}

/** The Parts tab with nothing on it: "No parts on this job." / "No parts on this work order.". */
export function partsNoneWords(workOrder: boolean): string {
  return workOrder ? "No parts on this work order." : PART_WORDS.none;
}

/** "Used: 4 L", for a finished job (read-only). */
export function usedWords(qty: number, unit: PartUnit): string {
  return `Used: ${qtyWords(qty, unit)}`;
}

/**
 * The Parts tab's rows: the parts on the job (by part number), then any other part marked used
 * (added from the list), by part number. A used line for a part not in the packet's list is
 * still shown (by its id) so nothing typed is hidden.
 */
export function partRows(parts: PacketParts, used: PartUsed[]): PartRow[] {
  const usedOf = new Map(used.map((u) => [u.item_id, u.qty]));
  const byNumber = (a: { part_number: string }, b: { part_number: string }) => a.part_number.localeCompare(b.part_number);
  const onJob = [...parts.allocated].sort(byNumber).map((a) => ({
    item_id: a.item_id, part_number: a.part_number, name: a.name, unit: a.unit, onJob: a.qty, used: usedOf.get(a.item_id) ?? null,
  }));
  const seen = new Set(onJob.map((r) => r.item_id));
  const extra = used
    .filter((u) => !seen.has(u.item_id))
    .map((u) => {
      const item = parts.list.find((l) => l.item_id === u.item_id);
      return { item_id: u.item_id, part_number: item?.part_number ?? u.item_id, name: item?.name ?? "", unit: item?.unit ?? "each", onJob: null, used: u.qty };
    })
    .sort(byNumber);
  return [...onJob, ...extra];
}

/**
 * A "Used" box: blank means not used (the line is removed); otherwise more than 0, and a whole
 * number for an "each" part. The same rules as inventory_apply_checkin, so check-in never refuses.
 */
export function checkPartQty(text: string, unit: PartUnit, partNumber: string): { qty: number | null; problem: string | null } {
  const s = text.trim().replace(",", ".");
  if (s === "") return { qty: null, problem: null };
  if (!/^\d*\.?\d+$/.test(s)) return { qty: null, problem: PART_WORDS.moreThan0 };
  const qty = Number(s);
  if (!(qty > 0)) return { qty: null, problem: PART_WORDS.moreThan0 };
  if (unit === "each" && !Number.isInteger(qty)) return { qty: null, problem: wholeUnitsWords(partNumber) };
  return { qty, problem: null };
}
// ---------------------------------------------------------------- second exploratory pass (2026-12-31)
// Words approved by the overseer (Derek's 2026-12-31 go-ahead); modules/jobs/tests/explore2.test.ts.

/** #5: a permit's name, trimmed: needed, and at most 60 characters (the database says the same). */
export const PERMIT_KIND_MAX = 60;
export function permitKindProblem(kind: string): string | null {
  const k = kind.trim();
  if (!k) return PLAN_WORDS.permitKind;
  if (k.length > PERMIT_KIND_MAX) return PLAN_WORDS.permitKindLong;
  return null;
}

/** #6: certifications apply to our own crew only; outside and client work orders have none. */
export function certsApply(kind: "ours" | "outside" | "client"): boolean {
  return kind === "ours";
}
export function certsToSave(kind: "ours" | "outside" | "client", ids: string[]): string[] {
  return certsApply(kind) ? ids : [];
}

/** #10: a due date before today warns, never blocks. */
export const PAST_DUE_WORDS = "That due date is in the past.";
export function dueDateWarning(dueOn: string | null | undefined, today: string): string | null {
  return dueOn && dueOn < today ? PAST_DUE_WORDS : null;
}
/** #10: the Job page's warning, while the job isn't done (or cancelled). */
export function jobDueWarnings(dueOn: string | null | undefined, today: string, status: string): string[] {
  if (status === "done" || status === "cancelled") return [];
  const w = dueDateWarning(dueOn, today);
  return w ? [`Warning: ${w}`] : [];
}

/** #13: My jobs with no signal: why there's no Take out, or why there's nothing. */
export function offlineMyJobsWords(knownScheduled: number): string {
  return knownScheduled > 0 ? "You're offline. Connect to take a job out." : "You're offline. Connect to see your jobs.";
}

/**
 * #13: the scheduled jobs (or work orders) My jobs saved when last online, for this person only.
 * null when none are saved for them, or what's saved can't be read.
 */
export type KnownSchedule<S, W> = { scheduled: S[] | null; work: W[] | null };
export function knownSchedule<S = unknown, W = unknown>(raw: string | null, userId: string): KnownSchedule<S, W> | null {
  if (!raw) return null;
  try {
    const v = JSON.parse(raw) as { userId?: unknown; scheduled?: unknown; work?: unknown };
    if (!v || v.userId !== userId) return null;
    const list = (x: unknown) => x === null || Array.isArray(x);
    if (!list(v.scheduled) || !list(v.work)) return null;
    return { scheduled: v.scheduled as S[] | null, work: v.work as W[] | null };
  } catch {
    return null;
  }
}

/** #15: the tab a page address asks for ("?tab=permits"), if the page has it; null: the first tab. */
export function tabFrom(search: string, tabIds: string[]): string | null {
  const t = new URLSearchParams(search).get("tab");
  return t && tabIds.includes(t) ? t : null;
}