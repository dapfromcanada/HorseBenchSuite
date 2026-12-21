import type { BadgeTone } from "@/components/app/StatusBadge";

/**
 * Quotes and change orders (slice 5.5): the words and plain rules the quote screens use. No React,
 * no database: node tests read this file (tests/quotes.test.ts). The database's quote sentences
 * (QUOTE_MESSAGES, isQuoteMessage) are in rules.ts with the invoice ones.
 */
export const quoteLabel = (n: number) => `Q-${n}`;
export const changeOrderLabel = (n: number) => `CO-${n}`;
/** The Change orders tab's link to the quote. money_job_agreed_v1.quote_number is already the label ("Q-1001"). */
export const openQuoteWords = (label: string) => `Open ${label}`;

export const STYLE_WORDS = {
  one_line: "One line",
  time_and_materials: "Time and materials",
  full: "Full",
} as const;
export type QuoteStyle = keyof typeof STYLE_WORDS;

export const QUOTE_STATUS_BADGE: Record<string, { label: string; tone: BadgeTone }> = {
  draft: { label: "Draft", tone: "neutral" },
  approved: { label: "Approved to send", tone: "todo" },
  accepted: { label: "Accepted", tone: "done" },
  declined: { label: "Declined", tone: "danger" },
};

export const QUOTE_LINE_KINDS = {
  labour: "Labour",
  material: "Material",
  outside: "Outside work",
  permit: "Permit",
  other: "Other",
} as const;

export const PLANNED_KINDS = {
  ours: "Ours",
  outside: "Outside",
  client: "Client",
} as const;

export const ANSWER_HOW = {
  signed: "Signed",
  email: "Email",
  phone: "Phone",
  in_person: "In person",
} as const;

export type QuoteButton = "delete" | "approve" | "answer" | "make_job" | "print" | "copy";

/**
 * The buttons a quote or change order offers, by status. Nothing without `quotes`; Approve to send
 * only with `approve_quotes`; Make job once, on an accepted quote; Copy to new quote on any quote
 * (a change order is never copied or made into a job).
 */
export function quoteButtons(
  q: { status: string; job_id: string | null },
  can: { canQuote: boolean; canApprove: boolean },
  isChangeOrder: boolean,
): QuoteButton[] {
  if (!can.canQuote) return [];
  const out: QuoteButton[] = [];
  if (q.status === "draft") {
    out.push("delete");
    if (can.canApprove) out.push("approve");
  }
  if (q.status === "approved") out.push("answer");
  if (q.status === "accepted" && !q.job_id && !isChangeOrder) out.push("make_job");
  out.push("print");
  if (!isChangeOrder) out.push("copy");
  return out;
}

/** Search by number ("2031" or "Q-2031"), customer or title. */
export function matchesQuoteSearch(q: { number: number; customer_name: string | null; title: string }, search: string): boolean {
  const s = search.trim().toLowerCase().replace(/^q-/, "");
  if (!s) return true;
  return String(q.number).includes(s) || (q.customer_name ?? "").toLowerCase().includes(s) || q.title.toLowerCase().includes(s);
}
