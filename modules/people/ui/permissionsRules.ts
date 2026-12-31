/**
 * Screen rules for Phase 5 slice 5.1 (SPEC "Phase 5, slice 5.1: roles and switches"): the Person
 * page's Permissions tab and Invite person. No React and no database, so node --test can check
 * them (tests/permissions.test.ts). The database decides; these only choose what to show.
 */

/** One row of foundation_person_permissions(user_id). */
export type PermRow = {
  permission: string;
  label: string;
  /** What the person's role gets: the shop's default, else the built-in one. */
  roleDefault: boolean;
  /** The person's own switch; null = "use the default". */
  choice: boolean | null;
  /** What they may do now. */
  allowed: boolean;
  changeable: boolean;
  reason: string | null;
};

/** Only an admin (code owner) changes someone's permissions; office and tech read them. */
export function canSetPermissions(role: string | undefined | null): boolean {
  return role === "owner";
}

/** The pick-one list's first choice. */
export function permDefaultLabel(row: PermRow): string {
  return `Default (${row.roleDefault ? "on" : "off"})`;
}

/** The pick-one list's value: "" (Default), "on" or "off". */
export function permValue(row: PermRow): "" | "on" | "off" {
  return row.choice === null ? "" : row.choice ? "on" : "off";
}

export function choiceFromValue(value: string): boolean | null {
  return value === "on" ? true : value === "off" ? false : null;
}

/** The line under each permission. */
export function permNote(row: PermRow, first: string): string {
  if (!row.changeable) return row.reason ?? "";
  return row.allowed ? `${first} can do this now.` : `${first} can't do this now.`;
}

/** "Sam can now ___." for each permission in foundation's fixed list. */
const DOES: Readonly<Record<string, string>> = {
  customers: "add and change customers",
  jobs: "add and change jobs",
  schedule: "assign and move work",
  stock: "receive stock",
  billing: "make invoices and record payments",
  certifications: "record other people's certifications",
  see_others_time: "see other people's time",
  see_sale_prices: "see part sale prices",
  see_cost: "see part cost",
  ai_approve: "approve AI suggestions",
};

/** After a save: what the person can do now (SPEC: "Saved. Sam can now receive stock."). */
export function permSavedWords(first: string, row: PermRow, allowed: boolean): string {
  const does = DOES[row.permission];
  if (!does) return allowed ? `Saved. ${first} can now: ${row.label}.` : `Saved. ${first} can't now: ${row.label}.`;
  return allowed ? `Saved. ${first} can now ${does}.` : `Saved. ${first} can't ${does} now.`;
}

/** Foundation's refusals from the permission functions, shown as they come. */
export const PERMISSION_MESSAGES: readonly string[] = [
  "Only an admin can change this.",
  "An admin always has every permission.",
  "That person isn't in this business.",
  "There is no such permission.",
  "Only an admin or the office can see other people's permissions.",
];

export function isPermissionMessage(message: string): boolean {
  return PERMISSION_MESSAGES.includes(message);
}

// --------------------------------------------------------------------------------- Invite person

/** Inviting is admin only (foundation's invite-user refuses anyone else). */
export function canInvite(role: string | undefined | null): boolean {
  return role === "owner";
}

export const INVITE_ROLES: ReadonlyArray<{ value: string; label: string }> = [
  { value: "tech", label: "Tech" },
  { value: "office", label: "Office" },
  { value: "owner", label: "Admin" },
];

export type InviteInput = { fullName: string; email: string; role: string };
export type InviteProblems = Partial<Record<keyof InviteInput, string>>;

/** The same checks and words as foundation's invite-user, before anything is sent. */
export function inviteProblems(input: InviteInput): InviteProblems {
  const p: InviteProblems = {};
  if (!input.fullName.trim()) p.fullName = "Enter the person's full name.";
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(input.email.trim())) p.email = "Enter a valid email address.";
  if (!INVITE_ROLES.some((r) => r.value === input.role)) p.role = "Choose a role: Admin, Office or Tech.";
  return p;
}

/**
 * What invite-user's answer shows. Its own answers are JSON {ok, step, error}: a refusal or a
 * failed step comes with a plain sentence, shown as it comes (the plan's people limit too). Anything
 * else (the gateway's words, no body, a crash) is "refused: false": the screen shows can't-reach.
 */
export function inviteAnswerWords(
  status: number,
  body: unknown,
  fullName: string,
): { ok: boolean; words: string; refused?: boolean; overPlan?: string } {
  const b = (body ?? {}) as { ok?: unknown; email?: unknown; step?: unknown; error?: unknown; over_plan?: unknown };
  if (status === 200 && b.ok === true) {
    const email = typeof b.email === "string" ? b.email : "";
    const words = `Invite sent. ${fullName} gets an email at ${email} to set a password.`;
    // Slice 5.10: past the plan it's saved, and foundation's sentence comes with it (yellow box).
    if (typeof b.over_plan === "string" && b.over_plan) {
      return { ok: true, words, overPlan: `${fullName} is invited. ${b.over_plan}` };
    }
    return { ok: true, words };
  }
  if (b.ok === false && typeof b.step === "string" && typeof b.error === "string" && b.error) {
    return { ok: false, words: b.error, refused: true };
  }
  return { ok: false, words: "", refused: false };
}

// -------------------------------------------------------------------------- Person page actions
// Change role, Turn off, Turn back on, Send invite again (SPEC "Phase 5, slice 5.1"). Admin only,
// through foundation (foundation_set_person_role, foundation_set_person_status, invite-user with
// resend). Not on your own page: an admin turning themself off or stepping down is left to another
// admin (the database refuses the last admin anyway).

export type PersonAction = "role" | "resend" | "off" | "on";

export function personActions(
  me: { role: string; userId: string } | null | undefined,
  person: { id: string; status: string },
): PersonAction[] {
  if (!me || me.role !== "owner" || me.userId === person.id) return [];
  if (person.status === "disabled") return ["role", "on"];
  if (person.status === "invited") return ["role", "resend", "off"];
  return ["role", "off"];
}

const ROLE_WORDS: Readonly<Record<string, string>> = { owner: "Admin", office: "Office", tech: "Tech" };

/** Change role with the current role (or none) chosen changes nothing, so it isn't saved. */
export function roleProblem(current: string, chosen: string): string | null {
  return !chosen || chosen === current ? "Pick a different role." : null;
}

export function roleSavedWords(name: string, role: string): string {
  return `Saved. ${name} is now ${ROLE_WORDS[role] ?? role}.`;
}

/** After Turn off or Turn back on, from the status foundation says the person has now. */
export function statusSavedWords(name: string, status: string): string {
  if (status === "disabled") return `${name} is turned off. They can't sign in.`;
  if (status === "invited") {
    return `${name} is turned back on. They haven't set a password yet: send the invite again if they need it.`;
  }
  return `${name} is turned back on.`;
}

/** The Turn off question's message (SPEC: allowed with scheduled work, which shows as a problem). */
export function turnOffMessage(name: string): string {
  return `${name} can't sign in until an admin turns them back on. Nothing is deleted. Work scheduled for them shows as a problem.`;
}

/**
 * The Turn off box's message (slice 5.10 part G: allow and warn). open = the person's work orders
 * that aren't done or cancelled, as supervisor or crew; null = they couldn't be checked, so it
 * says so rather than showing the plain box (a missing warning is worse than an extra one).
 */
export function turnOffWarning(name: string, open: number | null): string {
  if (open === null) {
    return `We couldn't check ${name}'s work orders. Any that aren't done will show as problems. Turn ${name} off?`;
  }
  if (open === 0) return turnOffMessage(name);
  if (open === 1) {
    return `${name} is on 1 work order that isn't done. It'll show as a problem until someone else is put on it. Turn ${name} off?`;
  }
  return `${name} is on ${open} work orders that aren't done. They'll show as problems until someone else is put on them. Turn ${name} off?`;
}

/** Rows of scheduling's scheduling_work_order_v1 (the columns the count needs). */
export type WorkOrderRow = {
  work_order_id: string;
  status: string;
  supervisor_id: string | null;
  crew_ids: ReadonlyArray<string> | null;
};

/** How many work orders, not done or cancelled, the person is on as supervisor or crew. */
export function countOpenWorkOrders(rows: ReadonlyArray<WorkOrderRow>, userId: string): number {
  const open = new Set<string>();
  for (const r of rows) {
    if (r.status === "done" || r.status === "cancelled") continue;
    if (r.supervisor_id === userId || (r.crew_ids ?? []).includes(userId)) open.add(r.work_order_id);
  }
  return open.size;
}

/**
 * After Turn back on (slice 5.10): foundation's foundation_plan_over_sentence, or null within the
 * plan. If it couldn't be read ("unknown"), the box says so rather than nothing.
 */
export function turnOnOverPlanWords(sentence: string | null | "unknown"): string | null {
  if (sentence === "unknown") return "We couldn't check your plan's people count. If you're past it, we'll contact you.";
  return sentence && sentence.trim() ? sentence : null;
}

// ------------------------------------------------------------------------------- Cancel invite
// Slice 5.10: an admin, on someone else's page, while the person is still invited. Foundation also
// checks "never signed in" and "no work or records" and refuses in its own words (shown as they come).

export function canCancelInvite(
  me: { role: string; userId: string } | null | undefined,
  person: { id: string; status: string },
): boolean {
  return !!me && me.role === "owner" && me.userId !== person.id && person.status === "invited";
}

export function cancelInviteQuestion(name: string): { title: string; message: string } {
  return { title: `Cancel ${name}'s invite?`, message: "The invite link stops working and you can invite the right email." };
}

/** invite-user's answer to {cancel: true, user_id}. */
export function cancelAnswerWords(
  status: number,
  body: unknown,
  fullName: string,
): { ok: boolean; words: string; refused?: boolean } {
  const b = (body ?? {}) as { ok?: unknown; cancelled?: unknown; step?: unknown; error?: unknown };
  if (status === 200 && b.ok === true && b.cancelled === true) {
    return { ok: true, words: `${fullName}'s invite is cancelled. You can invite the right email now.` };
  }
  if (b.ok === false && typeof b.step === "string" && typeof b.error === "string" && b.error) {
    return { ok: false, words: b.error, refused: true };
  }
  return { ok: false, words: "", refused: false };
}

/** invite-user's answer to {resend: true, user_id}. */
export function resendAnswerWords(
  status: number,
  body: unknown,
  fullName: string,
): { ok: boolean; words: string; refused?: boolean } {
  const b = (body ?? {}) as { ok?: unknown; resent?: unknown; email?: unknown; step?: unknown; error?: unknown };
  if (status === 200 && b.ok === true && b.resent === true && typeof b.email === "string") {
    return { ok: true, words: `Invite sent again. ${fullName} gets a new email at ${b.email}.` };
  }
  if (b.ok === false && typeof b.step === "string" && typeof b.error === "string" && b.error) {
    return { ok: false, words: b.error, refused: true };
  }
  return { ok: false, words: "", refused: false };
}

/** Foundation's refusals from the role and status functions, shown as they come. */
export const ACTION_MESSAGES: readonly string[] = [
  "Only an admin can change this.",
  "That person isn't in this business.",
  "There is no such role.",
  "There is no such status.",
  "This business needs at least one admin.",
];
const PLAN_LIMIT = /^Your plan allows \d+ (people|person)\. Contact us to add more\.$/;

export function isActionMessage(message: string): boolean {
  return ACTION_MESSAGES.includes(message) || PLAN_LIMIT.test(message);
}