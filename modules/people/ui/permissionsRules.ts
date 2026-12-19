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
): { ok: boolean; words: string; refused?: boolean } {
  const b = (body ?? {}) as { ok?: unknown; email?: unknown; step?: unknown; error?: unknown };
  if (status === 200 && b.ok === true) {
    const email = typeof b.email === "string" ? b.email : "";
    return { ok: true, words: `Invite sent. ${fullName} gets an email at ${email} to set a password.` };
  }
  if (b.ok === false && typeof b.step === "string" && typeof b.error === "string" && b.error) {
    return { ok: false, words: b.error, refused: true };
  }
  return { ok: false, words: "", refused: false };
}
