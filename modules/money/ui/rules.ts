import type { BadgeTone } from "@/components/app/StatusBadge";

/**
 * The words money's screens use. MESSAGES are the database's own sentences (SPEC "Rules to
 * enforce", migration 20261209700000_money_phase3.sql): a refused save shows one of these, or
 * plain "couldn't save" words, never a raw database message. FORM_WORDS are the forms' own field
 * hints, new in slice (l) (listed in the report for Derek's OK).
 */
export const MESSAGES = {
  setUpTaxes: "Set up your labour rate and taxes first.",
  setUpNumbers: "Set up your invoice numbers first.",
  officeOnly: "Only the office can see invoices.",
  billingOff: "You can't work on invoices. Ask an admin to turn it on for you.",
  notThisBusiness: "That invoice isn't in this business.",
  notThisJob: "That job isn't in this business.",
  locked: "An approved invoice can't be changed. Void it and make a new one.",
  person: "A person has to approve this invoice.",
  nothingToBill: "This invoice has nothing to bill.",
  moreThanZero: "Enter more than 0.",
  priceBelowZero: "A price can't be below 0.",
  describeLine: "Say what this line is for.",
  voidReason: "Say why you're voiding it.",
  draftsDelete: "Drafts can be deleted instead.",
  approveFirst: "Approve the invoice before recording a payment.",
  throughPage: "Invoices are changed only through the invoice page.",
  settingsKept: "Money settings can't be removed. Change them instead.",
  paidNoVoid: "This invoice has a payment on it, so it can't be voided.",
  futurePayment: "The payment date can't be in the future.",
} as const;

export function isDatabaseMessage(m: string): boolean {
  return (
    (Object.values(MESSAGES) as string[]).includes(m) ||
    /^Job \d+ isn't done yet\.$/.test(m) ||
    /^Job \d+ already has invoice \d+\.$/.test(m) ||
    /^Job \d+ already has a draft invoice\.$/.test(m) ||
    /^That's more than the \$[\d,]+\.\d\d still owing\.$/.test(m) ||
    /^Invoice numbers already go up to (\d+)\. Choose a number above \1\.$/.test(m) ||
    isQuoteMessage(m) ||
    isStepMessage(m)
  );
}

/**
 * Quotes and change orders (slice 5.5): the database's own sentences (migration
 * 20261222030000_money_quotes.sql), shown word for word.
 */
export const QUOTE_MESSAGES = {
  noQuotes: "You can't work on quotes. Ask an admin to turn it on for you.",
  noApprove: "You can't approve quotes. Ask an admin to turn it on for you.",
  nothingToPrice: "This quote has nothing to price.",
  coNothingToPrice: "This change order has nothing to price.",
  approveFirst: "Approve this quote before recording the customer's answer.",
  coApproveFirst: "Approve this change order before recording the customer's answer.",
  locked: "This quote was approved. Make a new version instead.",
  coLocked: "This change order was approved. Make a new one instead.",
  onlyAccepted: "Only an accepted quote can become a job.",
  pickJobType: "Pick a job type for this quote before making the job.",
  notThisQuote: "That quote isn't in this business.",
  notThisCo: "That change order isn't in this business.",
  whoAnswered: "Say who gave the answer.",
  answerDate: "Enter the date of the answer.",
  futureAnswer: "The answer date can't be in the future.",
  howAnswered: "Pick how they answered.",
  acceptedOrDeclined: "Pick accepted or declined.",
  woTitle: "Give the work order a title.",
  woNotOnQuote: "That work order isn't on this quote.",
  adminOnly: "Only an admin can change this.",
  person: "A person has to do this.",
  chooseCustomer: "Choose a customer.",
  chooseSite: "Choose a site.",
  otherBusiness: "This record belongs to another business.",
  otherVendor: "That vendor isn't in your business.",
  onlyFiles: "Only PDF, JPG or PNG files can be added, up to 20 MB.",
  fileFailed: "The file didn't upload. Try again.",
  amountTooBig: "Enter an amount up to 999,999.99.",
  titleTooLong: "Keep the title to 120 characters or fewer.",
  // jobs' sentences that Make job can bring back (DECISIONS 2026-12-21).
  woOff: "Work orders are turned off. Turn them on in Settings to make more than one.",
} as const;

export function isQuoteMessage(m: string): boolean {
  return (
    (Object.values(QUOTE_MESSAGES) as string[]).includes(m) ||
    /^Q-\d+ already has job \d+\.$/.test(m) ||
    /^This quote already has job \d+\.$/.test(m) ||
    /^Job \d+ is (done|cancelled)\. A change order can't be added\.$/.test(m) ||
    /^(Q|CO)-\d+ was good until \d{4}-\d\d-\d\d\.$/.test(m) ||
    /^.+ is archived\. Bring it back first\.$/.test(m) ||
    m === "That site isn't one of this customer's." ||
    m === "That equipment isn't at this site."
  );
}

export const FORM_WORDS = {
  amount: "Enter an amount like 110.00.",
  number: "Enter a number, like 2 or 1.5.",
  rate: "Enter a rate like 13 or 13.5.",
  wholeDays: "Enter a whole number of days, 0 or more.",
  wholeAboveZero: "Enter a whole number above 0.",
  taxName: "Enter the tax name, like HST.",
  date: "Choose a day.",
  method: "Choose how it was paid.",
  notRegistered: "Not registered for GST/HST: no tax is charged.",
  title: "Give it a title.",
} as const;

// ---------------------------------------------------------------- money in cents

/** 54975 -> "$549.75" (the business's currency; CAD shows "$"). */
export function dollars(cents: number, currency = "CAD"): string {
  return (cents / 100).toLocaleString("en-CA", { style: "currency", currency });
}

/** "549.75", "$1,234.5", "110" -> cents; null when it isn't an amount (at most 2 decimals). */
export function parseCents(text: string): number | null {
  const t = text.trim().replace(/^\$/, "");
  if (!/^(\d{1,3}(,\d{3})+|\d+)(\.\d{1,2})?$/.test(t)) return null;
  const [whole, part = ""] = t.replace(/,/g, "").split(".");
  return Number(whole) * 100 + Number((part + "00").slice(0, 2));
}

/** Cents back into the field's words: 11000 -> "110.00". */
export function centsText(cents: number | null | undefined): string {
  return cents === null || cents === undefined ? "" : (cents / 100).toFixed(2);
}

/** "2", "1.5", "0.25" -> the number; null when it isn't one (at most 4 decimals). */
export function parseQty(text: string): number | null {
  const t = text.trim();
  if (!/^\d+(\.\d{1,4})?$|^\.\d{1,4}$/.test(t)) return null;
  return Number(t);
}

/** A whole number (digits only); null otherwise. */
export function parseWhole(text: string): number | null {
  const t = text.trim();
  return /^\d+$/.test(t) ? Number(t) : null;
}

/** A tax rate: up to 2 decimals, below 100; null otherwise. */
export function parseRate(text: string): number | null {
  const t = text.trim().replace(/%$/, "").trim();
  if (!/^\d{1,2}(\.\d{1,2})?$/.test(t)) return null;
  return Number(t);
}

/** A quantity as people write it: 3.5, 4, 1.6667 -> "1.67". */
export function qtyWords(qty: number): string {
  return String(Math.round(qty * 100) / 100);
}

// ---------------------------------------------------------------- status

export type InvoiceStatus = "draft" | "approved" | "void";
export type ShownStatus = "draft" | "approved" | "paid" | "overdue" | "void";

/** Badges (SPEC "Screens": Draft, Approved, Paid, Overdue, Void). */
export const STATUS_BADGE: Readonly<Record<ShownStatus, { tone: BadgeTone; label: string }>> = {
  draft: { tone: "todo", label: "Draft" },
  approved: { tone: "todo", label: "Approved" },
  paid: { tone: "done", label: "Paid" },
  overdue: { tone: "danger", label: "Overdue" },
  void: { tone: "neutral", label: "Void" },
};

/** What an invoice shows: Paid and Overdue are approved invoices with their balance. */
export function shownStatus(i: { status: string; paid: boolean; overdue: boolean }): ShownStatus {
  if (i.status === "draft") return "draft";
  if (i.status === "void") return "void";
  if (i.paid) return "paid";
  if (i.overdue) return "overdue";
  return "approved";
}

/** "Invoice 2326"; a draft has no number yet. */
export function invoiceTitle(number: number | null): string {
  return number === null ? "Draft invoice" : `Invoice ${number}`;
}

export const KIND_WORDS: Readonly<Record<string, string>> = {
  labour: "Labour",
  part: "Part",
  other: "Other",
  // Slice 5.6: lines the database works out.
  quoted: "Quoted",
  change_order: "Change order",
  outside: "Outside",
  less_billed: "Less",
};

export const METHODS: ReadonlyArray<{ value: string; label: string }> = [
  { value: "e-transfer", label: "E-transfer" },
  { value: "cheque", label: "Cheque" },
  { value: "cash", label: "Cash" },
  { value: "card", label: "Card" },
  { value: "other", label: "Other" },
];

// ---------------------------------------------------------------- exploratory pass 2026-12-12 (new words, for Derek's OK)

/** E9: why a draft has no Print page; null when the invoice can be printed. */
export function printBlocked(status: string): string | null {
  return status === "draft" ? "This invoice is a draft. Approve it before printing." : null;
}

// ---------------------------------------------------------------- Phase 4 wording (DECISIONS 2026-12-18, X9)

/**
 * Pass 3 (Derek approved 2026-12-19): Void is offered only on an approved invoice with no payment
 * on it. The database refuses a paid one anyway (X1); this keeps the button and its dialog away.
 */
export function canVoid(i: { status: string; paid_cents: number }): boolean {
  return i.status === "approved" && i.paid_cents === 0;
}

/** A void invoice's payment and line pages (Derek approved 2026-12-18). */
export const VOID_LOCKED = "A void invoice can't be changed.";

/** Why an invoice's Record payment page shows no form; null when a payment can be recorded. */
export function paymentBlocked(status: string): string | null {
  if (status === "draft") return MESSAGES.approveFirst;
  if (status === "void") return VOID_LOCKED;
  return null;
}

/** Why an invoice's Add line / Change line page shows no form; null when it can be changed. */
export function lineBlocked(status: string): string | null {
  if (status === "approved") return MESSAGES.locked;
  if (status === "void") return VOID_LOCKED;
  return null;
}

/**
 * What an invoice address says when nothing loads. The database shows someone without billing no
 * invoices, so they get the reason (refusalWords); someone with billing gets "couldn't find".
 */
export function notFoundWords(canBill: boolean, officeWords: string, isOffice = false): string {
  return canBill ? officeWords : refusalWords(isOffice);
}

/**
 * Billing (slice 5.1): who may work on invoices is foundation_caller_can('billing'). Until the
 * database answers, the screens use the role's built-in default (admin and office yes, tech no),
 * so with no switches set they look as they did. The database decides every change anyway.
 */
export function roleCanBill(role: string | null): boolean {
  return role === "owner" || role === "office";
}

/** Why someone can't work on invoices: an office person switched off, or anyone else. */
export function refusalWords(isOffice: boolean): string {
  return isOffice ? MESSAGES.billingOff : MESSAGES.officeOnly;
}

/**
 * E14: what Money settings says after a save. The database never stores a next invoice number
 * that's already used (it moves to the first free one), so when the stored number isn't the one
 * typed, say so.
 */
export function savedSettingsWords(typedNext: number | null, storedNext: number | null): string {
  if (typedNext === null || storedNext === null || typedNext === storedNext) return "Saved.";
  return `Saved. Invoice ${typedNext} is already used, so the next invoice will be ${storedNext}.`;
}

/** The list's search: number or customer name. */
export function matchesSearch(r: { number: number | null; customer_name: string | null }, words: string): boolean {
  const w = words.trim().toLowerCase();
  if (!w) return true;
  return String(r.number ?? "").includes(w) || (r.customer_name ?? "").toLowerCase().includes(w);
}

// ---------------------------------------------------------------- quote words (exploratory pass 2026-12-27, overseer)

type QuoteTotal = { style: string; total_cents: number; estimate_cents: number | null; currency: string };

/** A time and materials quote with nothing priced: its total of 0 isn't a price of $0.00. */
const byTheHourOnly = (q: QuoteTotal) => q.style === "time_and_materials" && q.total_cents === 0;

/** A quote's Total on its page and in print: "$4,800.00", or "Time and materials" with nothing priced. */
export function quoteTotalWords(q: QuoteTotal): string {
  return byTheHourOnly(q) ? "Time and materials" : dollars(q.total_cents, q.currency);
}

/** The same in the Quotes list: "T&M, about $2,400.00", or "T&M" with no estimate. */
export function quoteListTotalWords(q: QuoteTotal): string {
  if (!byTheHourOnly(q)) return dollars(q.total_cents, q.currency);
  return q.estimate_cents ? `T&M, about ${dollars(q.estimate_cents, q.currency)}` : "T&M";
}

/** The question before a quote or change order is approved. */
export function approveTitle(label: string, q: QuoteTotal): string {
  return `Approve ${label} to send, ${byTheHourOnly(q) ? "time and materials" : dollars(q.total_cents, q.currency)}?`;
}

/** What it says under the question. A change order has no Copy button. */
export function approveMessage(isChangeOrder: boolean): string {
  return `It can't be changed after. ${isChangeOrder ? "Add another change order for more work." : "Copy it to make a new version."}`;
}

/** A link to a job: "Job 1361"; "Open the job" when its number can't be read. */
export function jobLinkWords(number: number | null): string {
  return number === null ? "Open the job" : `Job ${number}`;
}

// ---------------------------------------------------------------- second exploratory pass (2026-12-31, words from the overseer)

/** The most an amount on the quote form can be, in cents (999,999.99): money_save_quote refuses more. */
const MAX_AMOUNT_CENTS = 99_999_999;

/** What's wrong with an amount typed on the quote form; null when nothing is. */
export function amountError(text: string, required: boolean): string | null {
  if (text.trim() === "") return required ? FORM_WORDS.amount : null;
  const cents = parseCents(text);
  if (cents === null) return FORM_WORDS.amount;
  return cents > MAX_AMOUNT_CENTS ? QUOTE_MESSAGES.amountTooBig : null;
}

/** What's wrong with a quote's title; null when nothing is. Counts characters as the database does. */
export function quoteTitleError(title: string): string | null {
  const t = title.trim();
  if (!t) return FORM_WORDS.title;
  return [...t].length > 120 ? QUOTE_MESSAGES.titleTooLong : null;
}

/**
 * The words around a printed quote's total: it's before tax, and the business's own tax (HST, GST) comes on
 * the invoice. taxName is null when it isn't set up or this person can't read money settings. A business
 * that isn't registered charges no tax, so its total is just the total.
 */
export function printQuoteTotal(registered: boolean | null, taxName: string | null): { label: string; tax: string | null } {
  if (registered === false) return { label: "Total", tax: null };
  return { label: "Total before tax", tax: `${taxName || "Tax"} is added on the invoice.` };
}

/** What Make job says it makes: the expected work orders (0: none, or work orders are off) and the permits. */
export function makeJobMessage(workOrders: number, permits: number): string {
  const count = (n: number, what: string) => `${n} ${what}${n === 1 ? "" : "s"}`;
  const job = workOrders ? `The job gets ${count(workOrders, "work order")}, open, with no day yet` : "The job gets work order 1, titled after the quote";
  return `${job}${permits ? `, and ${count(permits, "permit")}, needed` : ""}.`;
}

/** A printed quote's or change order's heading, and the browser's title: "Quote Q-1004". */
export function quotePrintTitle(kind: "quote" | "change_order", label: string): string {
  return `${kind === "quote" ? "Quote" : "Change order"} ${label}`;
}

// ---------------------------------------------------------------- slice 5.6: billing in steps

/**
 * The database's own 5.6 sentences (migration 20261222100000_money_billing_steps.sql), shown word
 * for word. The ones with a job, invoice or work order number are matched in isStepMessage.
 */
export const STEP_MESSAGES = {
  depositZero: "Enter more than 0. For no deposit, don't make one.",
  percentRange: "Enter a percent from 0.01 to 100.",
  amountOrPercent: "Enter an amount or a percent, not both.",
  noEstimate: "This quote has no estimate. Enter an amount instead.",
  belowZero: "Earlier invoices already bill more than this job's total. Void one first.",
  stepLocked: "A deposit or progress invoice can't be changed. Delete it and make a new one.",
  workedOut: "This line is worked out for you. To change it, delete the draft and make it again.",
  outsidePage: "Change outside billing on the work order page.",
  pickHow: "Pick how to bill it.",
  markupPercent: "Enter the markup percent.",
  markupBelowZero: "The markup can't be less than 0.",
  // Words from 5.1 and jobs' 5.4 that these screens can bring back.
  noCost: "You can't see costs. Ask an admin to turn it on for you.",
  onlyOutside: "Only outside work orders have a vendor.",
  costBelowZero: "The cost can't be less than 0.",
  otherBusiness: "This record belongs to another business.",
} as const;

export function isStepMessage(m: string): boolean {
  return (
    (Object.values(STEP_MESSAGES) as string[]).includes(m) ||
    /^Job \d+ has no quote, so it can't have a deposit or progress invoice\.$/.test(m) ||
    /^Job \d+ is cancelled\.$/.test(m) ||
    /^Job \d+ already has its final invoice\.$/.test(m) ||
    /^Job \d+ already has a draft deposit invoice\.$/.test(m) ||
    /^Job \d+ already has deposit invoice \d+\.$/.test(m) ||
    /^That would bill \$[\d,]+\.\d\d more than the agreed \$[\d,]+\.\d\d\.$/.test(m) ||
    /^Deposit invoice draft for job \d+ is still open\. Approve or delete it first\.$/.test(m) ||
    /^Progress invoice \d+ draft for job \d+ is still open\. Approve or delete it first\.$/.test(m) ||
    /^Choose how to bill outside work order \d+: .+\.$/.test(m) ||
    /^Enter the actual cost of outside work order \d+: .+\.$/.test(m) ||
    /^Invoice \d+ was voided\. Delete this draft and make it again\.$/.test(m) ||
    /^Invoice (\d+) subtracts this one\. Void invoice \1 first\.$/.test(m)
  );
}

type KindFields = { kind?: string | null; sequence?: number | null; is_final?: boolean | null };

/** The invoice's kind badge: "Deposit", "Progress 1", "Final" (a job from a quote); null otherwise. */
export function invoiceKindBadge(i: KindFields): string | null {
  if (i.kind === "deposit") return "Deposit";
  if (i.kind === "progress") return `Progress ${i.sequence ?? ""}`.trim();
  if (i.is_final) return "Final";
  return null;
}

/** The Print page's title: "Deposit invoice 2045", "Progress invoice 1 (2046)", "Invoice 2047". */
export function printTitle(i: KindFields & { number: number | null }): string {
  if (i.kind === "deposit") return i.number === null ? "Draft deposit invoice" : `Deposit invoice ${i.number}`;
  if (i.kind === "progress") {
    const name = `Progress invoice ${i.sequence ?? ""}`.trim();
    return i.number === null ? `Draft ${name.toLowerCase()}` : `${name} (${i.number})`;
  }
  return invoiceTitle(i.number);
}

/** Quoted vs actual: "$1,200.00 over", "$300.00 under", "On quote"; "—" with no actual. */
export function differenceWords(diff: number | null, currency = "CAD"): string {
  if (diff === null) return "—";
  if (diff === 0) return "On quote";
  return `${dollars(Math.abs(diff), currency)} ${diff > 0 ? "over" : "under"}`;
}

/** Lines the database works out (the quote, change orders, outside work, Less lines). */
export function lineIsWorkedOut(kind: string): boolean {
  return !["labour", "part", "other"].includes(kind);
}

/** "30", "33.33", "12.5%" -> the percent; null when it isn't one (at most 2 decimals). */
export function parsePercent(text: string): number | null {
  const t = text.trim().replace(/%$/, "").trim();
  if (!/^\d{1,3}(\.\d{1,2})?$/.test(t)) return null;
  return Number(t);
}

/** A deposit or progress invoice's amount, by dollars or by percent, or the field's words. */
export function stepAmount(
  by: "amount" | "percent",
  text: string,
): { amount_cents: number | null; percent: number | null; error?: undefined } | { error: string } {
  if (by === "percent") {
    const p = parsePercent(text);
    if (p === null || p < 0.01 || p > 100) return { error: STEP_MESSAGES.percentRange };
    return { amount_cents: null, percent: p };
  }
  const cents = parseCents(text);
  if (/^-/.test(text.trim()) || cents === 0) return { error: MESSAGES.moreThanZero };
  if (cents === null) return { error: FORM_WORDS.amount };
  return { amount_cents: cents, percent: null };
}

/** How an outside work order is billed (the Work order page's money piece). */
export const OUTSIDE_HOW: ReadonlyArray<{ value: "at_cost" | "markup" | "customer_pays"; label: string }> = [
  { value: "at_cost", label: "At cost" },
  { value: "markup", label: "Markup" },
  { value: "customer_pays", label: "Customer pays" },
];

/** Quoted vs actual's rows, in order. */
export const QVA_ROWS: Readonly<Record<string, string>> = {
  labour: "Labour",
  material: "Material",
  outside: "Outside",
  permit: "Permits",
  other: "Other",
};

/** Under the Quoted vs actual table when a row's actual is hidden (overseer, DECISIONS 2026-12-24). */
export const QVA_HIDDEN = "Some costs are hidden from you.";

/** Under the table when a quoted row has no actual to compare (overseer, DECISIONS 2026-12-24). */
export function qvaLeftOutWords(names: readonly string[]): string {
  return `The difference leaves out ${names.join(", ")}: no actual yet.`;
}

type QvaRow = {
  kind: string;
  quoted_cents: number;
  actual_cents: number | null;
  actual_hours: number | null;
  difference_cents: number | null;
  /** The job's quote is time and materials; its estimate with accepted change orders, if it has one. */
  time_and_materials?: boolean | null;
  estimate_cents?: number | null;
};

/**
 * The line under a row's name, so each cell holds one number: Material's cost (its actual is the
 * selling price), and that Outside's actual is the vendor's cost without our markup (overseer, 2026-12-27).
 */
export function qvaRowNote(
  row: { kind: string; actual_cents: number | null; actual_cost_cents: number | null },
  currency = "CAD",
): string | null {
  if (row.kind === "material" && row.actual_cost_cents !== null) return `Cost ${dollars(row.actual_cost_cents, currency)}`;
  if (row.kind === "outside" && row.actual_cents !== null) return "Actual is cost, before markup";
  return null;
}

/** "Estimate $3,333" (cents only when there are some), as the Job page's agreed total says it. */
export function estimateWords(cents: number, currency = "CAD"): string {
  return `Estimate ${dollars(cents, currency).replace(/\.00$/, "")}`;
}

/**
 * A row as it shows. On a time and materials job a row with nothing quoted has a blank quoted and
 * difference: nothing was quoted at $0, so its work isn't "over" (overseer, DECISIONS 2026-12-24).
 */
export function qvaRowShown<R extends QvaRow & { quoted_hours: number | null }>(
  row: R,
): Omit<R, "quoted_cents"> & { quoted_cents: number | null } {
  if (!row.time_and_materials || row.quoted_cents !== 0) return row;
  return { ...row, quoted_cents: null, quoted_hours: null, difference_cents: null };
}

/**
 * The Total row of Quoted vs actual. The database leaves an actual blank when the person can't read
 * it; adding the rest up would be a wrong number, so then the total's actual and difference are blank.
 * Otherwise the difference is the actual less what was quoted for the rows with an actual (the sum of
 * the rows' differences). leftOut names the rows with no actual to compare, which it leaves out: Other
 * never has one, nor has labour with hours but no hourly rate.
 * Time and materials: with an estimate, quoted is the estimate and the difference compares to it.
 * Without one, quoted is blank when nothing is quoted, and the difference is blank when any work has
 * nothing quoted to compare with.
 */
export function qvaTotal(
  rows: readonly QvaRow[],
): { quoted: number | null; actual: number | null; difference: number | null; hidden: boolean; leftOut: string[] } {
  const byTheHour = rows.some((r) => r.time_and_materials);
  const estimate = rows[0]?.estimate_cents ?? null;
  const sum = rows.reduce((s, r) => s + r.quoted_cents, 0);
  const quoted = estimate ?? (byTheHour && rows.every((r) => r.quoted_cents === 0) ? null : sum);
  const blank = rows.filter((r) => r.actual_cents === null);
  if (blank.some((r) => r.kind !== "other" && !(r.kind === "labour" && r.actual_hours !== null))) {
    return { quoted, actual: null, difference: null, hidden: true, leftOut: [] };
  }
  const actual = rows.reduce((s, r) => s + (r.actual_cents ?? 0), 0);
  const unquotedWork = byTheHour && rows.some((r) => r.quoted_cents === 0 && (r.actual_cents ?? 0) !== 0);
  if (quoted === null || (estimate === null && unquotedWork)) {
    return { quoted, actual, difference: null, hidden: false, leftOut: [] };
  }
  return {
    quoted,
    actual,
    difference: actual - (quoted - blank.reduce((s, r) => s + r.quoted_cents, 0)),
    hidden: false,
    leftOut: blank.filter((r) => r.quoted_cents !== 0 || (r.actual_hours ?? 0) > 0).map((r) => QVA_ROWS[r.kind] ?? r.kind),
  };
}
