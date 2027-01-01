// Stations' plain checks and words (modules/stations/ui/rules.ts). Run: node --test modules/stations/tests/rules.test.ts
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import {
  answerTone, badgeProblem, cleanBadge, DATABASE_MESSAGES, isDatabaseMessage, kioskRequest, kindWords, looksLikeKey,
  resultWords, SCAN_MESSAGES, scanWhere, SCREEN_WORDS, stationProblems,
} from "../ui/rules.ts";

const here = dirname(fileURLToPath(import.meta.url));
const migrations = join(here, "..", "db", "migrations");
const sql = readdirSync(migrations).filter((f) => f.endsWith(".sql")).map((f) => readFileSync(join(migrations, f), "utf8")).join("\n");
const inSql = (m: string) => sql.includes(m.replaceAll("'", "''"));

test("every database message in rules.ts is in the migrations, word for word", () => {
  for (const m of [...DATABASE_MESSAGES, ...Object.values(SCAN_MESSAGES)]) assert.ok(inSql(m), m);
  assert.ok(inSql("There's already a station called "), "the duplicate-name message");
});

test("the setup and key words match the spec", () => {
  assert.equal(SCREEN_WORDS.keyOnce, "Copy this key now. You won't see it again.");
  assert.ok(inSql(SCREEN_WORDS.setupMissing));
});

test("the kiosk's and the firmware's no-answer words are the same", () => {
  const c = readFileSync(join(here, "..", "firmware", "scan_point", "main", "scan_logic.h"), "utf8");
  const py = readFileSync(join(here, "..", "firmware", "sim", "sim.py"), "utf8");
  assert.ok(c.includes(SCREEN_WORDS.kioskNoAnswer));
  assert.ok(py.includes(SCREEN_WORDS.kioskNoAnswer));
});

test("isDatabaseMessage", () => {
  assert.ok(isDatabaseMessage("That key is already revoked."));
  assert.ok(isDatabaseMessage("There's already a station called Bay 2."));
  assert.ok(!isDatabaseMessage("permission denied for table stations"));
});

test("station name and place", () => {
  assert.deepEqual(stationProblems("Bay 2", ""), { name: null, place: null });
  assert.equal(stationProblems("  ", "").name, "A station's name is 1 to 60 characters.");
  assert.equal(stationProblems("x".repeat(61), "").name, "A station's name is 1 to 60 characters.");
  assert.equal(stationProblems("Bay", "x".repeat(61)).place, "A station's place is 60 characters at most.");
});

test("badge codes", () => {
  assert.equal(cleanBadge(" gr0003 "), "GR0003");
  assert.equal(badgeProblem("gr0003"), null);
  assert.equal(badgeProblem("GR-3"), "A badge code is 4 to 40 letters and digits.");
  assert.equal(badgeProblem("ABC"), "A badge code is 4 to 40 letters and digits.");
  assert.equal(badgeProblem("A".repeat(41)), "A badge code is 4 to 40 letters and digits.");
});

test("device keys", () => {
  assert.ok(looksLikeKey("hbs_st_" + "a1".repeat(20)));
  assert.ok(looksLikeKey("hbs_st_test_bay_2_scan_point_000000000000002"));
  assert.ok(!looksLikeKey("sb_publishable_abc"));
  assert.ok(!looksLikeKey("hbs_st_short"));
});

test("only ok is green", () => {
  assert.equal(answerTone({ result: "ok", message: "" }), "done");
  for (const r of ["unknown_badge", "unknown_work_order", "not_allowed", "bad_key", "off", "too_many", "error"]) {
    assert.equal(answerTone({ result: r, message: "" }), "danger", r);
  }
});

test("words", () => {
  assert.equal(kindWords("scan_point"), "Scan point");
  assert.equal(kindWords("kiosk"), "Kiosk");
  assert.equal(resultWords("unknown_badge"), "Unknown badge");
});

// The kiosk must never scan as whoever is signed in on the tablet: a turned-off person's session
// would be refused by foundation's client guard ("This record belongs to another business.").
// kioskRequest takes only the kiosk's own setup, so no session can get into the call (overseer,
// 2026-12-31).
test("the kiosk's scan carries only the public key and its device key", () => {
  const legacy = kioskRequest({ apiUrl: "http://127.0.0.1:54321/", publicKey: "eyJ.public.anon", deviceKey: "hbs_st_dev" },
                              "GR0003", "1352-2", "start", "2026-12-31T12:00:00.000Z");
  assert.equal(legacy.url, "http://127.0.0.1:54321/rest/v1/rpc/stations_scan");
  assert.deepEqual(legacy.headers, { apikey: "eyJ.public.anon", "Content-Type": "application/json", Authorization: "Bearer eyJ.public.anon" });
  assert.deepEqual(JSON.parse(legacy.body), { key: "hbs_st_dev", badge: "GR0003", work_order: "1352-2", action: "start",
                                              scanned_at: "2026-12-31T12:00:00.000Z" });
  const publishable = kioskRequest({ apiUrl: "https://x.test", publicKey: "sb_publishable_abc", deviceKey: "hbs_st_dev" },
                                   "GR0003", "1352-2", "stop", "2026-12-31T12:00:00.000Z");
  assert.deepEqual(publishable.headers, { apikey: "sb_publishable_abc", "Content-Type": "application/json" });
});

test("the kiosk's data code builds its scan only with kioskRequest, and never reads the session for it", () => {
  const data = readFileSync(join(here, "..", "ui", "data.ts"), "utf8");
  const fn = data.slice(data.indexOf("export async function kioskScan"));
  const body = fn.slice(0, fn.indexOf("\n}\n"));
  assert.ok(body.includes("kioskRequest("), "kioskScan uses kioskRequest");
  for (const bad of ["session", "access_token", "auth.", "db()", "useSession"]) assert.ok(!body.includes(bad), bad);
});

test("a scan's card shows the other thing: the station on a work order, the work order on a station", () => {
  const s = { station_name: "Bay 2", work_order_code: "1001-1" };
  assert.equal(scanWhere(s, "work_order"), "Bay 2", "Work order page: the station");
  assert.equal(scanWhere(s, "station"), "Job 1001-1", "Station page: the work order");
  assert.equal(scanWhere({ station_name: "Bay 2", work_order_code: null }, "station"), "", "no work order: nothing");
});

test("ScanTable's cards (touch) and its desktop column both use scanWhere", () => {
  const src = readFileSync(join(here, "..", "ui", "ScanTable.tsx"), "utf8");
  assert.ok(src.includes("const where = (s: ScanRow) => scanWhere(s, show);"), "the cards use scanWhere");
  assert.ok(src.includes("<ListCell>{where(s)}</ListCell>"), "the desktop column uses the same words");
});
