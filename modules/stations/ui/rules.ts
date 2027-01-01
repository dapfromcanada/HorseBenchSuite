/**
 * Stations' words and plain checks (no React, no database), so node --test can check them
 * (modules/stations/tests/rules.test.ts). The database checks everything again; these only spare a
 * round trip and keep the words the same everywhere.
 */

/** Every sentence the database may refuse with, word for word (migration 20261231190000). */
export const DATABASE_MESSAGES = [
  "Stations isn't turned on for your business.",
  "You can't manage stations. Ask an admin to turn it on for you.",
  "A station's name is 1 to 60 characters.",
  "A station's place is 60 characters at most.",
  "A station is a scan point or a kiosk.",
  "There is no such station.",
  "That station is archived.",
  "A key's label is 60 characters at most.",
  "There is no such key.",
  "That key is already revoked.",
  "A badge code is 4 to 40 letters and digits.",
  "There is no such person.",
  "That badge code is already someone else's.",
  "There is no such badge.",
  "Press Start or Stop.",
] as const;

/** stations_scan's answers, as the device and the kiosk show them. */
export const SCAN_MESSAGES = {
  badKey: "This station's key isn't working. Ask the office.",
  off: "Stations isn't turned on for your business.",
  tooMany: "Too many scans. Wait a minute.",
  unknownBadge: "We don't know that badge.",
  unknownWorkOrder: "We can't find that work order.",
} as const;

export const SCREEN_WORDS = {
  keyOnce: "Copy this key now. You won't see it again.",
  noStations: "No stations yet. Add a station, then make it a key.",
  noBadges: "No badges yet. Set a badge for each person who scans.",
  noKeys: "No keys yet. Make a key for this station.",
  noScans: "No scans yet.",
  nobodyWorking: "Nobody is started on a work order right now.",
  kioskNeedsKey: "Enter this station's key. Ask the office for it.",
  kioskNoAnswer: "No answer from the office. Try again.",
  kioskNotKey: "That isn't a station key. It starts with hbs_st_.",
  setupMissing: "Add a station and give people badges first.",
} as const;

export function isDatabaseMessage(m: string): boolean {
  return (DATABASE_MESSAGES as readonly string[]).includes(m) || m.startsWith("There's already a station called ");
}

export type StationKind = "scan_point" | "kiosk";
export function kindWords(k: string): string {
  return k === "kiosk" ? "Kiosk" : k === "scan_point" ? "Scan point" : k;
}

/** Same checks as stations_add_station; null when fine. */
export function stationProblems(name: string, place: string): { name: string | null; place: string | null } {
  const n = name.trim();
  return {
    name: n.length < 1 || n.length > 60 ? "A station's name is 1 to 60 characters." : null,
    place: place.trim().length > 60 ? "A station's place is 60 characters at most." : null,
  };
}

/** Same rule as stations_set_badge: kept in capitals, 4 to 40 letters and digits. */
export function cleanBadge(code: string): string {
  return code.trim().toUpperCase();
}
export function badgeProblem(code: string): string | null {
  return /^[A-Z0-9]{4,40}$/.test(cleanBadge(code)) ? null : "A badge code is 4 to 40 letters and digits.";
}

/** A device key as stations_make_key makes it (the seed's test keys too). */
export function looksLikeKey(k: string): boolean {
  return /^hbs_st_[a-z0-9_]{20,80}$/.test(k.trim());
}

export type ScanAnswer = { result: string; message: string; first_name?: string | null; warnings?: string[] };

/**
 * The kiosk's one HTTP call, the same as a scan point's (firmware/sim/sim.py): the project's public
 * key and the station's device key only. It takes nothing but the kiosk's own setup, so whoever is
 * signed in on the tablet never goes into it: a turned-off person's session would be refused by
 * foundation's client guard. A legacy (JWT) public key also goes as the bearer; a publishable key
 * doesn't need one.
 */
export function kioskRequest(
  s: { apiUrl: string; publicKey: string; deviceKey: string },
  badge: string, workOrder: string, action: "start" | "stop", scannedAt: string,
): { url: string; headers: Record<string, string>; body: string } {
  const headers: Record<string, string> = { apikey: s.publicKey, "Content-Type": "application/json" };
  if (!s.publicKey.startsWith("sb_publishable_")) headers.Authorization = `Bearer ${s.publicKey}`;
  return {
    url: `${s.apiUrl.replace(/\/+$/, "")}/rest/v1/rpc/stations_scan`,
    headers,
    body: JSON.stringify({ key: s.deviceKey, badge, work_order: workOrder, action, scanned_at: scannedAt }),
  };
}

/** The kiosk's big line's tone: green only for ok, never for anything else. */
export function answerTone(a: ScanAnswer): "done" | "danger" {
  return a.result === "ok" ? "done" : "danger";
}

/** What a scan's result is called in lists. */
export function resultWords(r: string): string {
  switch (r) {
    case "ok": return "OK";
    case "unknown_badge": return "Unknown badge";
    case "unknown_work_order": return "Unknown work order";
    case "not_allowed": return "Not allowed";
    default: return r;
  }
}

/** "Nov 30, 2026, 3:04 PM" (GUI_Standards §10), in the browser's time zone. Empty for none. */
export function whenWords(iso: string | null | undefined): string {
  if (!iso) return "";
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return "";
  return d.toLocaleString("en-US", { month: "short", day: "numeric", year: "numeric", hour: "numeric", minute: "2-digit" });
}

export function actionWords(a: string): string {
  return a === "start" ? "Start" : a === "stop" ? "Stop" : a;
}

/** The "where" of a scan on a page about one thing: the other thing. On the Work order page
 *  (show="work_order") that is the station; on the Station page, the work order ("Job 1001-1"). */
export function scanWhere(s: { station_name: string; work_order_code: string | null }, show: "work_order" | "station"): string {
  if (show === "work_order") return s.station_name;
  return s.work_order_code ? `Job ${s.work_order_code}` : "";
}
