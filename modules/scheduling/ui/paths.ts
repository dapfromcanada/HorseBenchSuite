/**
 * scheduling's addresses. All live under the module's own page, /m/scheduling (the menu item the
 * shell builds from foundation_my_modules()), so the shell wires one route:
 * /m/scheduling/* -> SchedulingRoutes.
 */
export const SCHEDULING_BASE = "/m/scheduling";

const e = encodeURIComponent;

export const schedulingPaths = {
  schedule: SCHEDULING_BASE,
  /** The Schedule form for one job (opened from jobs' Job page). */
  scheduleJob: (jobId: string) => `${SCHEDULING_BASE}/job/${e(jobId)}`,
  /** jobs' Job page (jobs' own address, /m/jobs/job/<id>): where the form goes back to. */
  job: (jobId: string) => `/m/jobs/job/${e(jobId)}`,
};
