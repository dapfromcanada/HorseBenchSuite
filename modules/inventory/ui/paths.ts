/**
 * Parts' addresses. All live under the module's own page, /m/inventory (the menu item the shell
 * builds from foundation_my_modules(), named "Parts"), so the shell wires one route:
 * /m/inventory/* -> InventoryRoutes (agreed with shell by mail, 2026-12-09).
 * PARTS_SETUP_ROUTE is the setup step's screen (setup_steps.screen for module inventory).
 */
export const PARTS_BASE = "/m/inventory";
export const PARTS_SETUP_ROUTE = `${PARTS_BASE}/setup`;

export const paths = {
  parts: PARTS_BASE,
  addPart: `${PARTS_BASE}/new`,
  importParts: `${PARTS_BASE}/import`,
  part: (id: string) => `${PARTS_BASE}/part/${encodeURIComponent(id)}`,
  editPart: (id: string) => `${PARTS_BASE}/part/${encodeURIComponent(id)}/edit`,
  setup: PARTS_SETUP_ROUTE,
  /** Slice 5.7: every open to-buy line, grouped by vendor (the shell's Inventory -> To buy). */
  toBuy: `${PARTS_BASE}/buy`,
  /** jobs' Job page (jobs' own address, modules/jobs/ui/paths.ts; not imported, so no loop). */
  job: (id: string) => `/m/jobs/job/${encodeURIComponent(id)}`,
  /** jobs' Work order page, by number within the job (jobs' own address, slice 5.2). */
  workOrder: (jobId: string, n: number) => `/m/jobs/job/${encodeURIComponent(jobId)}/work-orders/${n}`,
};
