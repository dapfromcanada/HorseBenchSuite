// Stations' plain checks and words (modules/stations/ui/rules.ts). Run: node --test modules/stations/tests/rules.test.ts
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import {
  answerTone, badgeProblem, cleanBadge, DATABASE_MESSAGES, isDatabaseMessage, kindWords, looksLikeKey,
  resultWords, SCAN_MESSAGES, SCREEN_WORDS, stationProblems,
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
