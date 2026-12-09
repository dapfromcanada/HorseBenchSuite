/**
 * money's addresses. All live under the module's own page, /m/money (the menu item the shell
 * builds from foundation_my_modules()), so the shell wires one route: /m/money/* -> MoneyRoutes.
 * MONEY_SETTINGS_ROUTE is also the setup step's screen (setup_steps.screen for module money).
 */
export const MONEY_BASE = "/m/money";
export const MONEY_SETTINGS_ROUTE = `${MONEY_BASE}/settings`;

const e = encodeURIComponent;

export const paths = {
  invoices: MONEY_BASE,
  invoice: (id: string) => `${MONEY_BASE}/invoice/${e(id)}`,
  addLine: (id: string) => `${MONEY_BASE}/invoice/${e(id)}/line/new`,
  line: (id: string, lineId: string) => `${MONEY_BASE}/invoice/${e(id)}/line/${e(lineId)}`,
  payment: (id: string) => `${MONEY_BASE}/invoice/${e(id)}/payment`,
  print: (id: string) => `${MONEY_BASE}/invoice/${e(id)}/print`,
  settings: MONEY_SETTINGS_ROUTE,
  /** jobs' Job page (jobs' screen). */
  job: (jobId: string) => `/m/jobs/job/${e(jobId)}`,
};
