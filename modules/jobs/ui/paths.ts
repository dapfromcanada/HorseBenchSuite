/**
 * jobs' addresses. All live under the module's own page, /m/jobs (the menu item the shell builds
 * from foundation_my_modules()), so the shell wires one route: /m/jobs/* -> JobsRoutes.
 * JOB_TYPES_ROUTE is also the setup step's screen (setup_steps.screen for module jobs).
 */
export const JOBS_BASE = "/m/jobs";
export const JOB_TYPES_ROUTE = `${JOBS_BASE}/types`;

const e = encodeURIComponent;

export const paths = {
  jobs: JOBS_BASE,
  addJob: `${JOBS_BASE}/new`,
  job: (id: string) => `${JOBS_BASE}/job/${e(id)}`,
  /** Second exploratory pass #15: the Job page opened on one tab ("permits"). */
  jobTab: (id: string, tab: string) => `${JOBS_BASE}/job/${e(id)}?tab=${e(tab)}`,
  editJob: (id: string) => `${JOBS_BASE}/job/${e(id)}/edit`,
  markDone: (id: string) => `${JOBS_BASE}/job/${e(id)}/done`,
  /** Slice 5.2: a job's work orders, by number within the job. */
  workOrder: (jobId: string, n: number) => `${JOBS_BASE}/job/${e(jobId)}/work-orders/${n}`,
  addWorkOrder: (jobId: string) => `${JOBS_BASE}/job/${e(jobId)}/work-orders/new`,
  editWorkOrder: (jobId: string, n: number) => `${JOBS_BASE}/job/${e(jobId)}/work-orders/${n}/edit`,
  /** Slice 5.4: a job's permits. */
  addPermit: (jobId: string) => `${JOBS_BASE}/job/${e(jobId)}/permits/new`,
  permit: (jobId: string, permitId: string) => `${JOBS_BASE}/job/${e(jobId)}/permits/${e(permitId)}`,
  /** scheduling's Schedule form for one job, new or move (agreed by mail; scheduling owns the screen). */
  schedule: (id: string) => `/m/scheduling/job/${e(id)}`,
  /** Slice 5.5: money's New quote form (money's screen; shell wires the route, money's proposal 2026-12-21). */
  newQuote: "/m/money/quotes/new",
  types: JOB_TYPES_ROUTE,
  addType: `${JOB_TYPES_ROUTE}/new`,
  editType: (id: string) => `${JOB_TYPES_ROUTE}/${e(id)}`,
  /** The field screens (slice j): My jobs and the job on the tablet, by check-out id. */
  tablet: `${JOBS_BASE}/tablet`,
  tabletJob: (checkoutId: string) => `${JOBS_BASE}/tablet/${e(checkoutId)}`,
};
