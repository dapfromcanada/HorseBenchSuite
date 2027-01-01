/**
 * manuals' addresses. Everything lives under the module's own page, /m/manuals (the "Manuals"
 * menu item the shell builds from foundation_my_modules(); the setup step's route too), so the
 * shell wires one route: /m/manuals/* -> ManualsRoutes.
 */
export const MANUALS_BASE = "/m/manuals";

export const manualsPaths = {
  list: MANUALS_BASE,
  add: `${MANUALS_BASE}/add`,
  manual: (id: string) => `${MANUALS_BASE}/${id}`,
  /** One manual with one page open (from a search hit or an answer's "From: ..., page N"). */
  page: (id: string, page: number) => `${MANUALS_BASE}/${id}?page=${page}`,
};
