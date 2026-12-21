/**
 * Customers, sites and equipment: the field checks, shared by the forms, the import preview and
 * their tests. The database checks the same things again on save (migration
 * 20261207200000_customers_sites_equipment), with the same words, so the screens can't be got
 * around. Messages: modules/customers/SPEC.md "Rules to enforce". Province and postal code rules
 * and words are foundation's (modules/foundation/ui/businessDetailsRules.ts). They are written
 * out here because this file must run under Node as is (tests) and the app can't import .ts paths;
 * modules/customers/tests/rules.test.ts fails if any of them ever differs from foundation's.
 */

export const PROVINCES: ReadonlyArray<{ code: string; name: string }> = [
  { code: "AB", name: "Alberta" },
  { code: "BC", name: "British Columbia" },
  { code: "MB", name: "Manitoba" },
  { code: "NB", name: "New Brunswick" },
  { code: "NL", name: "Newfoundland and Labrador" },
  { code: "NT", name: "Northwest Territories" },
  { code: "NS", name: "Nova Scotia" },
  { code: "NU", name: "Nunavut" },
  { code: "ON", name: "Ontario" },
  { code: "PE", name: "Prince Edward Island" },
  { code: "QC", name: "Quebec" },
  { code: "SK", name: "Saskatchewan" },
  { code: "YT", name: "Yukon" },
];

/** "n3l0a1" -> "N3L 0A1". Anything that isn't 6 letters and digits is only put in capitals. */
export function tidyPostalCode(value: string): string {
  const s = value.replace(/\s/g, "").toUpperCase();
  return s.length === 6 ? `${s.slice(0, 3)} ${s.slice(3)}` : s;
}

export const MESSAGES = {
  name: "Add a name.",
  email: "Email looks like name@example.com.",
  needsSite: "Add at least one site: where the work happens.",
  provinceBad: "Province must be a Canadian province or territory.",
  postalBad: "Postal code looks like A1A 1A1.",
  changers: "Only an admin or office staff can change customers.",
  hasJobs: "This has jobs, so it can't be deleted. Archive it instead.",
  moveEquipment: "Equipment can only move between this customer's sites.",
  otherBusiness: "This record belongs to another business.",
} as const;

/**
 * Name length and phone shape (exploratory pass 2026-12-12, E10), from migration
 * 20261212170000_customers_name_length_phone with the same words. Kept apart from MESSAGES, whose
 * words are all in the first migration (rules.test.ts checks that file).
 */
export const NAME_MAX = 100;
export const FIELD_MESSAGES = {
  nameLong: "Keep the name to 100 characters or fewer.",
  phone: "Phone looks like 519-555-0123.",
} as const;

/** "Cambridge Conveyor Co." ends a sentence with no second full stop (as the database does). */
export function endSentence(name: string): string {
  return name.endsWith(".") ? name : `${name}.`;
}

export function duplicateCustomer(name: string): string {
  return `There's already a customer called ${endSentence(name)}`;
}

/**
 * Messages the database may send back for any save here. A message not on this list is never
 * shown as is: the screen shows its own "couldn't save" words with an error code instead.
 */
/** An office person whose "customers" switch is off (migration 20261219171600, same words). */
export const SWITCHED_OFF = "You can't change customers. Ask an admin to turn it on for you.";

/**
 * What a person who can't change customers is told on a form (Phase 5 slice 5.1): an office person
 * whose "customers" switch is off gets the switch words; anyone else (a tech, by default) today's.
 */
export function cantChangeWords(role: string | null): string {
  return role === "office" ? SWITCHED_OFF : `${MESSAGES.changers} Ask your admin.`;
}

export function isDatabaseMessage(m: string): boolean {
  return (
    (Object.values(MESSAGES) as string[]).includes(m) ||
    m === SWITCHED_OFF ||
    (Object.values(VENDOR_MESSAGES) as string[]).includes(m) ||
    /^There's already a vendor called .+$/.test(m) ||
    (Object.values(FIELD_MESSAGES) as string[]).includes(m) ||
    /^There's already a customer called .+$/.test(m) ||
    /^There's already a site called .+ for this customer\.$/.test(m) ||
    /^There's already equipment called .+ at this site\.$/.test(m) ||
    m === "A site can't move to another customer." ||
    /^.+ is archived\. Bring it back first\.$/.test(m)
  );
}

// Canada Post: no D, F, I, O, Q or U anywhere; no W or Z as the first letter (as foundation).
const POSTAL = /^[ABCEGHJ-NPRSTVXY][0-9][ABCEGHJ-NPRSTV-Z] [0-9][ABCEGHJ-NPRSTV-Z][0-9]$/;
const EMAIL = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

export function checkName(v: string): string | null {
  const s = v.trim();
  if (!s) return MESSAGES.name;
  return s.length <= NAME_MAX ? null : FIELD_MESSAGES.nameLong;
}

// A phone: an optional extension at the end ("ext 22", "ext. 22", "x22"), and before it only digits
// and the usual marks (a leading +, ( ) - . and spaces), 10 to 15 digits. The database
// (customers_phone_ok) checks the same.
const PHONE_EXTENSION = / *(?:ext\.?|x) *[0-9]{1,6}$/i;
const PHONE_MAIN = /^\+?[0-9 ().-]+$/;

/** Phone is optional, but must look like a phone number if given. */
export function checkPhone(v: string): string | null {
  const s = v.trim();
  if (!s) return null;
  const main = s.replace(PHONE_EXTENSION, "");
  const digits = main.replace(/[^0-9]/g, "").length;
  return PHONE_MAIN.test(main) && digits >= 10 && digits <= 15 ? null : FIELD_MESSAGES.phone;
}

export function checkEmail(v: string): string | null {
  const s = v.trim();
  return !s || EMAIL.test(s) ? null : MESSAGES.email;
}

/** Province is optional here (only the name is required), but must be one of the 13 if given. */
export function checkProvince(v: string): string | null {
  const s = v.trim().toUpperCase();
  return !s || PROVINCES.some((p) => p.code === s) ? null : MESSAGES.provinceBad;
}

export function checkPostal(v: string): string | null {
  const s = v.trim();
  return !s || POSTAL.test(tidyPostalCode(s)) ? null : MESSAGES.postalBad;
}

// ---------------------------------------------------------------- the three forms

export type CustomerFields = { name: string; contactName: string; phone: string; email: string; notes: string };
export type SiteFields = {
  name: string;
  street: string;
  city: string;
  province: string;
  postalCode: string;
  notes: string;
};
export type EquipmentFields = { name: string; make: string; model: string; serial: string; notes: string; siteId: string };

export const EMPTY_CUSTOMER: CustomerFields = { name: "", contactName: "", phone: "", email: "", notes: "" };
export const EMPTY_SITE: SiteFields = { name: "", street: "", city: "", province: "", postalCode: "", notes: "" };
export const EMPTY_EQUIPMENT: EquipmentFields = { name: "", make: "", model: "", serial: "", notes: "", siteId: "" };

/** One problem per field (null = fine). Checked when leaving a field, and all again on Save. */
export function checkCustomer(c: CustomerFields): Partial<Record<keyof CustomerFields, string | null>> {
  return { name: checkName(c.name), phone: checkPhone(c.phone), email: checkEmail(c.email) };
}

export function checkSite(s: SiteFields): Partial<Record<keyof SiteFields, string | null>> {
  return { name: checkName(s.name), province: checkProvince(s.province), postalCode: checkPostal(s.postalCode) };
}

export function checkEquipment(e: EquipmentFields): Partial<Record<keyof EquipmentFields, string | null>> {
  return { name: checkName(e.name) };
}

/** Every problem in a form, in field order, for the error box on Save. */
export function problemList<T extends string>(problems: Partial<Record<T, string | null>>): string[] {
  return Object.values(problems).filter((p): p is string => typeof p === "string");
}

/**
 * The error box's list for a form. With two records on one form (Add customer: the customer and
 * its first site), each problem starts with which one, as the import preview does ("Customer: Add
 * a name. Site: Add a name."); with one record (label null) the problems stand alone.
 */
export function saveProblems(parts: ReadonlyArray<readonly [string | null, Partial<Record<string, string | null>>]>): string[] {
  return parts.flatMap(([label, problems]) => problemList(problems).map((p) => (label ? `${label}: ${p}` : p)));
}

/** Blank -> null, everything trimmed: what the database would store anyway. */
function blankToNull(v: string): string | null {
  const s = v.trim();
  return s ? s : null;
}

export function customerRow(c: CustomerFields) {
  return {
    name: c.name.trim(),
    contact_name: blankToNull(c.contactName),
    phone: blankToNull(c.phone),
    email: blankToNull(c.email),
    notes: blankToNull(c.notes),
  };
}

export function siteRow(s: SiteFields) {
  return {
    name: s.name.trim(),
    street: blankToNull(s.street),
    city: blankToNull(s.city),
    province: blankToNull(s.province.toUpperCase()),
    postal_code: blankToNull(tidyPostalCode(s.postalCode.trim())),
    notes: blankToNull(s.notes),
  };
}

export function equipmentRow(e: EquipmentFields) {
  return {
    name: e.name.trim(),
    make: blankToNull(e.make),
    model: blankToNull(e.model),
    serial: blankToNull(e.serial),
    notes: blankToNull(e.notes),
  };
}

/** One line of an address: "2310 Paris Plains Church Rd, Paris, ON N3L 0A1". */
export function addressLine(s: {
  street: string | null;
  city: string | null;
  province: string | null;
  postal_code: string | null;
}): string {
  const last = [s.province, s.postal_code].filter(Boolean).join(" ");
  return [s.street, s.city, last].filter(Boolean).join(", ");
}

// ------------------------------------------------------------------------------------- jobs

/**
 * Jobs, read from jobs' view jobs_job_v1 (docs/DEPENDENCIES.md). The badge words and the job page
 * address are jobs' (modules/jobs/ui/rules.ts STATUS_BADGE, paths.ts paths.job), written out here
 * like foundation's; modules/customers/tests/rules.test.ts fails if they ever differ.
 */
export type JobBadgeTone = "done" | "todo" | "danger" | "neutral";
export const JOB_STATUS_BADGE: Readonly<Record<string, { tone: JobBadgeTone; label: string }>> = {
  open: { tone: "todo", label: "Open" },
  scheduled: { tone: "todo", label: "Scheduled" },
  checked_out: { tone: "todo", label: "Out" },
  done: { tone: "done", label: "Done" },
  cancelled: { tone: "neutral", label: "Cancelled" },
};
export function jobBadge(status: string): { tone: JobBadgeTone; label: string } {
  return JOB_STATUS_BADGE[status] ?? { tone: "danger", label: status };
}

/**
 * Open jobs = work still to do: status open, scheduled or checked_out (out on a tech's tablet: the
 * work is happening now). Done and cancelled are history. The list's "Open jobs" column.
 */
export const OPEN_JOB_STATUSES: ReadonlyArray<string> = ["open", "scheduled", "checked_out"];

/** jobs' Job page. */
export const jobPath = (id: string) => `/m/jobs/job/${encodeURIComponent(id)}`;

/** "2026-12-05" -> "Dec 5, 2026" (a date with no time: never shifted by time zone), as jobs shows it. */
export function dayWords(day: string | null): string {
  if (!day) return "";
  const [y, m, d] = day.split("-").map(Number);
  if (!y || !m || !d) return day;
  return new Date(Date.UTC(y, m - 1, d)).toLocaleDateString("en-CA", { month: "short", day: "numeric", year: "numeric", timeZone: "UTC" });
}

/** The date a job row shows: when it was done, else when it is due, else nothing. */
export function jobWhen(j: { status: string; due_on: string | null; done_on: string | null }): string {
  if (j.status === "done" && j.done_on) return `Done ${dayWords(j.done_on)}`;
  if (j.due_on && j.status !== "cancelled") return `Due ${dayWords(j.due_on)}`;
  return "";
}

// ---------------------------------------------------------------- vendors (Phase 5 slice 5.4)

/**
 * Vendors: the outside businesses a shop hires (migration 20261221030000_customers_vendors, the
 * same words). Name, phone, email, province and postal code are checked as customers' are.
 */
export const VENDOR_KINDS: ReadonlyArray<{ value: string; label: string }> = [
  { value: "contractor", label: "Contractor" },
  { value: "supplier", label: "Supplier" },
  { value: "rental", label: "Rental" },
  { value: "engineer", label: "Engineer" },
  { value: "other", label: "Other" },
];

export const VENDOR_MESSAGES = {
  changers: "Only an admin or office staff can change vendors.",
  switchedOff: "You can't change vendors. Ask an admin to turn it on for you.",
  kind: "Pick a kind: contractor, supplier, rental, engineer or other.",
  noDelete: "Vendors can't be deleted. Archive it instead.",
  notYours: "That vendor isn't in your business.",
} as const;

export function duplicateVendor(name: string): string {
  return `There's already a vendor called ${endSentence(name)}`;
}

/** As cantChangeWords, for vendors: an office person switched off, else anyone else's words. */
export function vendorCantChangeWords(role: string | null): string {
  return role === "office" ? VENDOR_MESSAGES.switchedOff : `${VENDOR_MESSAGES.changers} Ask your admin.`;
}

export function kindLabel(kind: string): string {
  return VENDOR_KINDS.find((k) => k.value === kind)?.label ?? kind;
}

export type VendorFields = {
  name: string;
  kind: string;
  contactName: string;
  phone: string;
  email: string;
  street: string;
  city: string;
  province: string;
  postalCode: string;
  accountNumber: string;
  paymentTerms: string;
  notes: string;
};

export const EMPTY_VENDOR: VendorFields = {
  name: "",
  kind: "",
  contactName: "",
  phone: "",
  email: "",
  street: "",
  city: "",
  province: "",
  postalCode: "",
  accountNumber: "",
  paymentTerms: "",
  notes: "",
};

export function checkKind(v: string): string | null {
  return VENDOR_KINDS.some((k) => k.value === v) ? null : VENDOR_MESSAGES.kind;
}

export function checkVendor(v: VendorFields): Partial<Record<keyof VendorFields, string | null>> {
  return {
    name: checkName(v.name),
    kind: checkKind(v.kind),
    phone: checkPhone(v.phone),
    email: checkEmail(v.email),
    province: checkProvince(v.province),
    postalCode: checkPostal(v.postalCode),
  };
}

/**
 * The row to save. Account number, payment terms and notes are only sent by someone who may see
 * them (withPrivate), so a save never blanks what the person couldn't read.
 */
export function vendorRow(v: VendorFields, withPrivate: boolean) {
  const row: Record<string, string | null> = {
    name: v.name.trim(),
    kind: v.kind,
    contact_name: blankToNull(v.contactName),
    phone: blankToNull(v.phone),
    email: blankToNull(v.email),
    street: blankToNull(v.street),
    city: blankToNull(v.city),
    province: blankToNull(v.province.toUpperCase()),
    postal_code: blankToNull(tidyPostalCode(v.postalCode.trim())),
  };
  if (withPrivate) {
    row.account_number = blankToNull(v.accountNumber);
    row.payment_terms = blankToNull(v.paymentTerms);
    row.notes = blankToNull(v.notes);
  }
  return row;
}