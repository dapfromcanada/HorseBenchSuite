/**
 * ai's addresses. Everything lives under the module's own page, /m/ai (the "Ask" menu item the
 * shell builds from foundation_my_modules(); the setup step's route too), so the shell wires one
 * route: /m/ai/* -> AiRoutes.
 */
export const AI_BASE = "/m/ai";

export const aiPaths = {
  ask: AI_BASE,
  /** The admin's Usage view (inside Ask). */
  usage: `${AI_BASE}/usage`,
};
