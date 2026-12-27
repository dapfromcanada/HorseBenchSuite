/**
 * People's screen rules, with no React and no database (modules/people/SPEC.md): what a
 * certification's status badge says, the counts on the People list, and the form's checks. The
 * messages are word for word the database's (the migrations in db/migrations/); the
 * test (modules/people/tests/people_rules.test.ts) checks that.
 *
 * Dates are plain days, "YYYY-MM-DD", in the business's own time zone (SPEC: issue and expiry are
 * dates). Valid on a day when issued_on <= day and (expires_on is empty or day <= expires_on).
 */

/** "Expires soon" means within 30 days of today (Derek, 2026-12-05). */
export const SOON_DAYS = 30;

export const MESSAGES = {
  needsName: "Add a name.",
  /** Migration 20261227100000_people_kind_name_length.sql. */
  nameTooLong: "Keep the name to 60 characters or fewer.",
  needsIssued: "Add the date it was issued.",
  expiryBeforeIssue: "The expiry date can't be before the issue date.",
  onlyAdminOffice: "Only an admin or office staff can change certifications.",
  noDelete: "Certifications can't be deleted. Archive it instead.",
  otherBusiness: "This record belongs to another business.",
  turnedOff: "People isn't turned on for this business.",
  /** Migration 20261224130500_people_admin_self_certify.sql (everyone but an admin; Derek, D9). */
  notOwn: "You can't enter your own certification. Ask another Admin or office person.",
  /** The screen's own: the kind list is a choice, and the database needs one. */
  needsKind: "Choose a certification.",
  /** The screen's own: a date field that isn't a real date. */
  badDate: "Enter a real date.",
} as const;

export function duplicateName(existing: string): string {
  return `There's already a certification called ${existing}.`;
}
export function alreadyHolds(person: string, kind: string): string {
  return `${person} already has ${kind}. Change the dates on it instead.`;
}
export function archivedKind(kind: string): string {
  return `${kind} is archived. Bring it back first.`;
}

/** Every fixed message the database can refuse a save with (shown as is when it does). */
export const DATABASE_MESSAGES: readonly string[] = [
  MESSAGES.needsName,
  MESSAGES.nameTooLong,
  MESSAGES.needsIssued,
  MESSAGES.expiryBeforeIssue,
  MESSAGES.onlyAdminOffice,
  MESSAGES.noDelete,
  MESSAGES.otherBusiness,
  MESSAGES.turnedOff,
  MESSAGES.notOwn,
];

/** The database's messages that name something; shown as is too. */
export const DATABASE_PATTERNS: readonly RegExp[] = [
  /^There's already a certification called .+\.$/,
  /^.+ already has .+\. Change the dates on it instead\.$/,
  /^.+ is archived\. Bring it back first\.$/,
];

export function isDatabaseMessage(message: string): boolean {
  return DATABASE_MESSAGES.includes(message) || DATABASE_PATTERNS.some((p) => p.test(message));
}

// ------------------------------------------------------------------------------- menu per person

/**
 * Foundation's refusals for the Menu section (foundation SPEC "Menu per person", migration
 * modules/foundation/db/migrations/20261212100000_person_menu.sql), shown as is.
 */
export const MENU_MESSAGES: readonly string[] = [
  "Only an admin can change this.",
  "An admin always sees everything.",
  "Money is only for the office.",
  "That person isn't in this business.",
  "There is no such module.",
];

export function isMenuMessage(message: string): boolean {
  return MENU_MESSAGES.includes(message);
}

/** Only an admin (code owner) sets someone's menu; office and techs don't see the section. */
export function canSetMenu(role: string | undefined | null): boolean {
  return role === "owner";
}

/** One row of foundation_person_menu(user_id). */
export type MenuRow = {
  moduleCode: string;
  name: string;
  roleDefault: boolean;
  /** null: no choice stored, the role default holds. */
  choice: boolean | null;
  shown: boolean;
  changeable: boolean;
  reason: string | null;
};

/**
 * The line under each tick box: why it can't change, the role default, or the person's choice and
 * the default ("Hidden for Tom. Role default: shown."; Derek, 2026-12-12). `first` is the
 * person's first name, as in the tab's intro.
 */
export function menuNote(row: MenuRow, first: string): string {
  if (!row.changeable) return row.reason ?? "";
  const dflt = row.roleDefault ? "shown" : "hidden";
  return row.choice === null ? `Role default: ${dflt}.` : `${row.choice ? "Shown" : "Hidden"} for ${first}. Role default: ${dflt}.`;
}

/** "Back to role defaults" has something to clear only when a choice is stored. */
export function hasMenuChoices(rows: readonly MenuRow[]): boolean {
  return rows.some((r) => r.changeable && r.choice !== null);
}

// ------------------------------------------------------------------------------------- days

const DAY_RE = /^(\d{4})-(\d{2})-(\d{2})$/;

/** A real calendar day "YYYY-MM-DD" (not Feb 30)? */
export function isDay(value: string): boolean {
  const m = DAY_RE.exec(value);
  if (!m) return false;
  const d = new Date(Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3])));
  return d.toISOString().slice(0, 10) === value;
}

/** Today in a time zone, as "YYYY-MM-DD". */
export function todayIn(timeZone: string, now: Date = new Date()): string {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).formatToParts(now);
  const get = (t: string) => parts.find((p) => p.type === t)?.value ?? "";
  return `${get("year")}-${get("month")}-${get("day")}`;
}

/** Whole days from a to b (b - a). Both "YYYY-MM-DD". */
export function daysBetween(a: string, b: string): number {
  return Math.round((Date.parse(`${b}T00:00:00Z`) - Date.parse(`${a}T00:00:00Z`)) / 86_400_000);
}

/** "Nov 30, 2026" (GUI_Standards.md §10). */
export function showDay(day: string | null): string {
  if (!day) return "";
  const d = new Date(`${day}T00:00:00Z`);
  return d.toLocaleDateString("en-US", { month: "short", day: "numeric", year: "numeric", timeZone: "UTC" });
}

// ------------------------------------------------------------------------------------- status

export type CertState = "valid" | "soon" | "expired" | "not_yet_valid";

/** Where a certification stands today. */
export function certState(issuedOn: string, expiresOn: string | null, today: string): CertState {
  if (today < issuedOn) return "not_yet_valid";
  if (expiresOn !== null && today > expiresOn) return "expired";
  if (expiresOn !== null && daysBetween(today, expiresOn) <= SOON_DAYS) return "soon";
  return "valid";
}

/** The tones of the shared StatusBadge (apps/web/src/components/app/StatusBadge.tsx). */
export type Badge = { tone: "done" | "todo" | "danger" | "neutral"; label: string };

/** The Person page's badge: Valid / Expires in N days / Expired (and Starts <date>). */
export function certBadge(issuedOn: string, expiresOn: string | null, today: string): Badge {
  const state = certState(issuedOn, expiresOn, today);
  if (state === "expired") return { tone: "danger", label: "Expired" };
  if (state === "not_yet_valid") return { tone: "todo", label: `Starts ${showDay(issuedOn)}` };
  if (state === "soon" && expiresOn) {
    const n = daysBetween(today, expiresOn);
    return { tone: "todo", label: n === 0 ? "Expires today" : n === 1 ? "Expires in 1 day" : `Expires in ${n} days` };
  }
  return { tone: "done", label: "Valid" };
}

/** The training matrix's cell: Valid / Expires soon / Expired (blank when not held). */
export function matrixBadge(issuedOn: string, expiresOn: string | null, today: string): Badge {
  const state = certState(issuedOn, expiresOn, today);
  if (state === "expired") return { tone: "danger", label: "Expired" };
  if (state === "soon") return { tone: "todo", label: "Expires soon" };
  if (state === "not_yet_valid") return { tone: "todo", label: `Starts ${showDay(issuedOn)}` };
  return { tone: "done", label: "Valid" };
}

/** "3 certifications, 1 expiring soon" / "1 certification" / "No certifications" (+ ", 1 expired"). */
export function holdingSummary(rows: ReadonlyArray<{ issuedOn: string; expiresOn: string | null }>, today: string): string {
  if (rows.length === 0) return "No certifications";
  const states = rows.map((r) => certState(r.issuedOn, r.expiresOn, today));
  const soon = states.filter((s) => s === "soon").length;
  const expired = states.filter((s) => s === "expired").length;
  const parts = [rows.length === 1 ? "1 certification" : `${rows.length} certifications`];
  if (soon) parts.push(`${soon} expiring soon`);
  if (expired) parts.push(`${expired} expired`);
  return parts.join(", ");
}

/**
 * Whether someone sees a person's certifications: their own, or anyone's with the certifications
 * permission (an admin always has it). Derek, 2026-12-24, audit D5: they are personal. The database
 * hides the rows (people_own_only); the screens say so instead of "No certifications".
 */
export function canReadCertsOf(me: { userId: string } | null | undefined, personId: string, certsOn: boolean): boolean {
  return Boolean(me) && (certsOn || me?.userId === personId);
}
export function certSummary(
  readable: boolean,
  rows: ReadonlyArray<{ issuedOn: string; expiresOn: string | null }>,
  today: string,
): string {
  return readable ? holdingSummary(rows, today) : "Not shown";
}
export function hiddenCertsMessage(fullName: string): string {
  return `You can't see ${fullName}'s certifications. Ask an admin to turn it on for you.`;
}
/** The matrix's "Show only expired or expiring" with nothing to show. */
export function noProblemsMessage(seesOthers: boolean): string {
  return seesOthers ? "No one has an expired or expiring certification." : "You have no expired or expiring certification.";
}

/** "valid today" for the Certifications list's count of holders. */
export function validOn(issuedOn: string, expiresOn: string | null, day: string): boolean {
  return issuedOn <= day && (expiresOn === null || day <= expiresOn);
}

// ------------------------------------------------------------------------------------- forms

export type CertForm = { kindId: string; issuedOn: string; expiresOn: string; note: string };
export type CertField = "kindId" | "issuedOn" | "expiresOn";
export const CERT_FIELDS: readonly CertField[] = ["kindId", "issuedOn", "expiresOn"];

/** What the form knows to check against: the person's other rows and the kinds. */
export type CertContext = {
  personName: string;
  /** Kind ids this person already holds, other than the row being changed. */
  heldKindIds: readonly string[];
  kinds: ReadonlyArray<{ id: string; name: string; archived: boolean }>;
  /** The kind the row being changed already has (it may stay, even if archived since). */
  currentKindId?: string | null;
};

export function checkCertField(field: CertField, f: CertForm, ctx: CertContext): string | null {
  if (field === "kindId") {
    if (!f.kindId) return MESSAGES.needsKind;
    const kind = ctx.kinds.find((k) => k.id === f.kindId);
    if (!kind) return MESSAGES.needsKind;
    if (kind.archived && kind.id !== ctx.currentKindId) return archivedKind(kind.name);
    if (ctx.heldKindIds.includes(kind.id)) return alreadyHolds(ctx.personName, kind.name);
    return null;
  }
  if (field === "issuedOn") {
    if (!f.issuedOn.trim()) return MESSAGES.needsIssued;
    if (!isDay(f.issuedOn.trim())) return MESSAGES.badDate;
    return null;
  }
  const exp = f.expiresOn.trim();
  if (!exp) return null; // blank = never expires
  if (!isDay(exp)) return MESSAGES.badDate;
  const iss = f.issuedOn.trim();
  if (isDay(iss) && exp < iss) return MESSAGES.expiryBeforeIssue;
  return null;
}

export function checkCert(f: CertForm, ctx: CertContext): string[] {
  return CERT_FIELDS.map((x) => checkCertField(x, f, ctx)).filter((m): m is string => m !== null);
}

/** The row the form saves: blank expiry = never (null), blank note = null, trimmed. */
export function certRow(f: CertForm): { kind_id: string; issued_on: string; expires_on: string | null; note: string | null } {
  return {
    kind_id: f.kindId,
    issued_on: f.issuedOn.trim(),
    expires_on: f.expiresOn.trim() || null,
    note: f.note.trim() || null,
  };
}

/** The longest name a certification type may have (the database checks the same). */
export const KIND_NAME_MAX = 60;

/** The kind form's name check: needed, not too long, and not another kind's name in any case. */
export function checkKindName(
  name: string,
  kinds: ReadonlyArray<{ id: string; name: string }>,
  selfId: string | null = null,
): string | null {
  const n = name.trim();
  if (!n) return MESSAGES.needsName;
  if (Array.from(n).length > KIND_NAME_MAX) return MESSAGES.nameTooLong;
  const other = kinds.find((k) => k.id !== selfId && k.name.toLowerCase() === n.toLowerCase());
  return other ? duplicateName(other.name) : null;
}

// ------------------------------------------------------------------------------------- who

/** Admin (code owner) and office change the matrix; a tech only looks (SPEC, Decisions). */
export function canEdit(role: string | undefined | null): boolean {
  return role === "owner" || role === "office";
}

/**
 * Whether the screens offer Add certification / Change / Delete on a person's page. Admin and
 * office, but not on their own page: the database refuses that ("You can't enter your own
 * certification..."), except for an admin, who may at any time (Derek, 2026-12-24, audit D9:
 * "Admin is god"; migration 20261224130500_people_admin_self_certify.sql). Derek, 2026-12-18 (X9):
 * don't show buttons that always fail. Who else is in the business (`_people`) no longer matters.
 *
 * certsOn (Phase 5 slice 5.1): the signed-in person's `certifications` permission
 * (foundation_caller_can), when known. Left out, the role decides, as before.
 */
export function canChangeCertsOf(
  me: { role: string; userId: string } | null | undefined,
  personId: string,
  _people: ReadonlyArray<{ id: string; role: string; status: string }>,
  certsOn?: boolean,
): boolean {
  if (!me || !(certsOn ?? canEdit(me.role))) return false;
  if (me.userId !== personId) return true;
  return me.role === "owner";
}

/**
 * Certification types' holder column. Someone who reads everyone's certifications sees the shop's
 * count. Anyone else reads only their own, so a count would look shop-wide but only ever be 0 or
 * 1: they see whether they hold it (Derek, 2026-12-18, X9). seesOthers is the certifications
 * permission (audit D5); left out, the role decides, as its default does.
 */
export function holdersHead(role: string | null | undefined, seesOthers: boolean = canEdit(role)): string {
  return seesOthers ? "People holding it (valid today)" : "You hold it (valid today)";
}
export function holdersCell(role: string | null | undefined, count: number, seesOthers: boolean = canEdit(role)): string {
  if (seesOthers) return String(count);
  return count > 0 ? "Yes" : "No";
}
export function holdersWords(role: string | null | undefined, count: number, seesOthers: boolean = canEdit(role)): string {
  if (seesOthers) return `${count} holding it (valid today)`;
  return count > 0 ? "You hold it (valid today)" : "You don't hold it today";
}

/** People shown to someone: everyone for admin and office; a tech sees only themself. */
export function visiblePeople<T extends { id: string }>(people: readonly T[], role: string, myId: string): T[] {
  return canEdit(role) ? [...people] : people.filter((p) => p.id === myId);
}

/** A certification type's badge: In use, or Archived (put away, not a problem). */
export function kindBadge(archived: boolean): Badge {
  return archived ? { tone: "neutral", label: "Archived" } : { tone: "done", label: "In use" };
}

/** The words for a person's status. */
export function personBadge(status: string): Badge {
  if (status === "active") return { tone: "done", label: "Active" };
  if (status === "invited") return { tone: "todo", label: "Invited" };
  return { tone: "todo", label: "Turned off" };
}

/** The words for a role code; never the raw "owner". */
export function roleWords(code: string): string {
  if (code === "owner") return "Admin";
  if (code === "office") return "Office";
  if (code === "tech") return "Tech";
  return code;
}
