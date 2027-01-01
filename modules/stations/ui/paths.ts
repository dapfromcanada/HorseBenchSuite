/**
 * Stations' addresses. Everything but the kiosk lives under /m/stations (the shell wires
 * /m/stations/* -> StationsRoutes, signed in, module on). The kiosk is /kiosk: full screen, no
 * menu, no sign-in; the shell wires it outside the app frame.
 */
export const STATIONS_BASE = "/m/stations";
export const STATIONS_SETUP_ROUTE = STATIONS_BASE;
export const KIOSK_ROUTE = "/kiosk";

export const paths = {
  stations: STATIONS_BASE,
  addStation: `${STATIONS_BASE}/new`,
  station: (id: string) => `${STATIONS_BASE}/station/${encodeURIComponent(id)}`,
  setBadge: `${STATIONS_BASE}/badge`,
  live: `${STATIONS_BASE}/live`,
  setup: STATIONS_SETUP_ROUTE,
  kiosk: KIOSK_ROUTE,
};
