// manuals' screen checks and words (modules/manuals/ui/rules.ts).
// Run: node --test modules/manuals/tests/rules.test.ts   (Node 24 runs .ts as is)
//
// Also checks that every spec message the screens show is written word for word in the
// database migration and in the converter's words, so they can never say different things.

import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { test } from "node:test";
import {
  checkFile,
  checkMakeModel,
  checkTitle,
  citeWords,
  dateWords,
  markParts,
  matchesManual,
  MAX_BYTES,
  MESSAGES,
  readAnswer,
  readConvertResult,
  statusBadge,
} from "../ui/rules.ts";

const here = new URL(".", import.meta.url);
const migrations = new URL("../db/migrations/", here);
const sql = readdirSync(migrations)
  .filter((f) => f.endsWith(".sql"))
  .map((f) => readFileSync(new URL(f, migrations), "utf8"))
  .join("\n")
  .replaceAll("''", "'");
const converterWords = readFileSync(new URL("../service/hbs_manuals/words.py", here), "utf8");

test("every spec message is the database's, word for word", () => {
  for (const key of ["off", "cant", "pdf", "size", "scanned", "title", "make", "missing", "addOne"] as const) {
    assert.ok(sql.includes(MESSAGES[key]), `${key}: "${MESSAGES[key]}" is in the migration`);
  }
});

test("the file messages are the converter's too", () => {
  for (const key of ["pdf", "size", "scanned", "missing"] as const) {
    assert.ok(converterWords.includes(MESSAGES[key]), `${key} is in service/hbs_manuals/words.py`);
  }
});

test("title: 1 to 120 characters", () => {
  assert.equal(checkTitle(""), MESSAGES.title);
  assert.equal(checkTitle("   "), MESSAGES.title);
  assert.equal(checkTitle("t".repeat(121)), MESSAGES.title);
  assert.equal(checkTitle("t".repeat(120)), null);
  assert.equal(checkTitle("  GR-200 manual  "), null);
});

test("make and model: 60 characters or fewer, blank is fine", () => {
  assert.equal(checkMakeModel(""), null);
  assert.equal(checkMakeModel("m".repeat(60)), null);
  assert.equal(checkMakeModel("m".repeat(61)), MESSAGES.make);
});

test("the file: a PDF, not empty, 50 MB at most", () => {
  assert.equal(checkFile(null), MESSAGES.chooseFile);
  assert.equal(checkFile({ name: "manual.docx", size: 10 }), MESSAGES.pdf);
  assert.equal(checkFile({ name: "manual", size: 10 }), MESSAGES.pdf);
  assert.equal(checkFile({ name: ".pdf", size: 10 }), MESSAGES.pdf);
  assert.equal(checkFile({ name: "manual.pdf", size: 0 }), MESSAGES.pdf);
  assert.equal(checkFile({ name: "manual.pdf", size: MAX_BYTES + 1 }), MESSAGES.size);
  assert.equal(checkFile({ name: "MANUAL.PDF", size: MAX_BYTES }), null);
  assert.equal(MAX_BYTES, 52428800);
});

test("status badges: colour, icon and word; archived first", () => {
  assert.deepEqual(statusBadge("ready", null), { tone: "done", label: "Ready" });
  assert.deepEqual(statusBadge("processing", null), { tone: "todo", label: "Processing" });
  assert.deepEqual(statusBadge("failed", null), { tone: "danger", label: "Failed" });
  assert.deepEqual(statusBadge("ready", "2026-12-31T10:00:00Z"), { tone: "neutral", label: "Archived" });
});

test("the snippet's marked words, from the search's chr(1) ... chr(2) marks", () => {
  assert.deepEqual(markParts("Cylinder head. \u0001Torque\u0002 the \u0001head\u0002 bolts"), [
    { text: "Cylinder head. ", marked: false },
    { text: "Torque", marked: true },
    { text: " the ", marked: false },
    { text: "head", marked: true },
    { text: " bolts", marked: false },
  ]);
  assert.deepEqual(markParts("no marks"), [{ text: "no marks", marked: false }]);
  assert.deepEqual(markParts(""), []);
  // A stray mark never hides text or marks the rest of the page.
  assert.deepEqual(markParts("a\u0002b\u0001c"), [
    { text: "ab", marked: false },
    { text: "c", marked: true },
  ]);
  // Markup in a page is plain text, never HTML (React prints it as text).
  assert.deepEqual(markParts("<b>x</b>"), [{ text: "<b>x</b>", marked: false }]);
});

test("the list's search box matches title, make or model", () => {
  const m = { title: "Grand River Shop Compressor GR-200 Service Manual", make: "Grand River", model: "GR-200" };
  assert.ok(matchesManual(m, ""));
  assert.ok(matchesManual(m, "gr-200"));
  assert.ok(matchesManual(m, "compressor"));
  assert.ok(!matchesManual(m, "hoist"));
  assert.ok(matchesManual({ title: "x", make: null, model: null }, "x"));
});

test("the converter's answer, read safely", () => {
  assert.deepEqual(readConvertResult({ status: "ready", message: "Ready.", pages: 3 }), {
    status: "ready",
    message: "Ready.",
    pages: 3,
  });
  assert.deepEqual(readConvertResult({ status: "failed", message: MESSAGES.scanned, pages: 0 }), {
    status: "failed",
    message: MESSAGES.scanned,
    pages: 0,
  });
  assert.deepEqual(readConvertResult(null), { status: "error", message: MESSAGES.readBroken, pages: 0 });
  assert.deepEqual(readConvertResult({ status: "weird" }), { status: "error", message: MESSAGES.readBroken, pages: 0 });
});

test("an answer from the manuals: cites only when answered", () => {
  const ok = readAnswer({
    status: "answered",
    message: "Torque the head bolts to 35 ft-lb.",
    cites: [{ manual_id: "m1", title: "GR-200 manual", page: 2 }],
    log_id: "l1",
  });
  assert.equal(ok.status, "answered");
  assert.deepEqual(ok.cites, [{ manual_id: "m1", title: "GR-200 manual", page: 2 }]);
  assert.equal(citeWords(ok.cites[0]), "From: GR-200 manual, page 2");

  const none = readAnswer({ status: "no_answer", message: MESSAGES.notFound, cites: [{ manual_id: "m1", title: "x", page: 1 }] });
  assert.deepEqual(none.cites, [], "no cites unless answered");
  assert.equal(none.message, "I couldn't find that in your manuals.");

  // An answered status with no cite is never shown as an answer.
  const bad = readAnswer({ status: "answered", message: "Made up.", cites: [] });
  assert.equal(bad.status, "no_answer");
  assert.equal(bad.message, MESSAGES.notFound);

  assert.equal(readAnswer(null).message, MESSAGES.askBroken);
  assert.equal(readAnswer({ status: "answered", message: "x", cites: [{ title: "x", page: "2" }] }).status, "no_answer");
});

test("dates as Nov 30, 2026", () => {
  assert.equal(dateWords("2026-11-30T15:00:00Z"), "Nov 30, 2026");
  assert.equal(dateWords(null), "");
});
