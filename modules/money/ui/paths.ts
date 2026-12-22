/**
 * money's addresses. All live under the module's own page, /m/money (the menu item the shell
 * builds from foundation_my_modules()), so the shell wires one route: /m/money/* -> MoneyRoutes.
 * MONEY_SETTINGS_ROUTE is also the setup step's screen (setup_steps.screen for module money).
 */
export const MONEY_BASE = "/m/money";
export const MONEY_SETTINGS_ROUTE = `${MONEY_BASE}/settings`;
/** Slice 5.5: Money -> Quotes (the shell's menu item points here). */
export const MONEY_QUOTES_ROUTE = `${MONEY_BASE}/quotes`;

const e = encodeURIComponent;

/** A quote or a change order: they share their pages. */
export type ParentRef = { kind: "quote" | "change_order"; id: string };

const parent = (p: ParentRef) => (p.kind === "quote" ? `${MONEY_BASE}/quotes/${e(p.id)}` : `${MONEY_BASE}/change-orders/${e(p.id)}`);

export const paths = {
  invoices: MONEY_BASE,
  invoice: (id: string) => `${MONEY_BASE}/invoice/${e(id)}`,
  addLine: (id: string) => `${MONEY_BASE}/invoice/${e(id)}/line/new`,
  line: (id: string, lineId: string) => `${MONEY_BASE}/invoice/${e(id)}/line/${e(lineId)}`,
  payment: (id: string) => `${MONEY_BASE}/invoice/${e(id)}/payment`,
  print: (id: string) => `${MONEY_BASE}/invoice/${e(id)}/print`,
  settings: MONEY_SETTINGS_ROUTE,
  // Slice 5.5: quotes and change orders.
  quotes: MONEY_QUOTES_ROUTE,
  newQuote: `${MONEY_QUOTES_ROUTE}/new`,
  quote: (id: string) => parent({ kind: "quote", id }),
  changeOrder: (id: string) => parent({ kind: "change_order", id }),
  newChangeOrder: (jobId: string) => `${MONEY_BASE}/job/${e(jobId)}/change-order/new`,
  parent,
  parentEdit: (p: ParentRef) => `${parent(p)}/edit`,
  parentLine: (p: ParentRef, lineId?: string) => `${parent(p)}/line/${lineId ? e(lineId) : "new"}`,
  parentPlanned: (p: ParentRef, plannedId?: string) => `${parent(p)}/work-order/${plannedId ? e(plannedId) : "new"}`,
  parentPrint: (p: ParentRef) => `${parent(p)}/print`,
  // Slice 5.6: deposit and progress invoices for a job made from a quote.
  newDeposit: (jobId: string) => `${MONEY_BASE}/job/${e(jobId)}/deposit/new`,
  newProgress: (jobId: string) => `${MONEY_BASE}/job/${e(jobId)}/progress/new`,
  /** jobs' Job page (jobs' screen). */
  job: (jobId: string) => `/m/jobs/job/${e(jobId)}`,
};
