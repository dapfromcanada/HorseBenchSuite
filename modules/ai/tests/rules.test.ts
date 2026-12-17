// ai's screen checks and words (modules/ai/ui/rules.ts).
// Run: node --test modules/ai/tests/rules.test.ts   (Node 24 runs .ts as is)
//
// Also checks that every message the screens know is written word for word in the service
// (modules/ai/service/hbs_ai/ask.py) or the database's migration, so they can never say
// different things.

import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { test } from "node:test";
import {
  allowanceLine,
  canSeeTotal,
  canSeeUsage,
  cellText,
  checkQuestion,
  dateWords,
  dollars,
  isServiceMessage,
  MESSAGES,
  readAskResult,
  resetWords,
  rowColumns,
  statusBadge,
  usedLine,
} from "../ui/rules.ts";

const here = new URL(".", import.meta.url);
const service = readFileSync(new URL("../service/hbs_ai/ask.py", here), "utf8");
const migrations = readdirSync(new URL("../db/migrations/", here))
  .map((f) => readFileSync(new URL(`../db/migrations/${f}`, here), "utf8"))
  .join("\n")
  .replaceAll("''", "'");

test("every message is the service's or the database's, word for word", () => {
  for (const [name, text] of Object.entries(MESSAGES)) {
    if (name === "offline") continue; // the screen's own (SPEC "Screens": Offline)
    assert.ok(service.includes(`"${text}"`) || migrations.includes(text), `${name}: ${text}`);
  }
});

test("the question: the service's rule", () => {
  assert.equal(checkQuestion(""), MESSAGES.type);
  assert.equal(checkQuestion("   "), MESSAGES.type);
  assert.equal(checkQuestion("x".repeat(500)), null);
  assert.equal(checkQuestion(` ${"x".repeat(500)} `), null, "trimmed first");
  assert.equal(checkQuestion("x".repeat(501)), MESSAGES.long);
  assert.equal(checkQuestion("How many open jobs are there?"), null);
});

test("money in dollars", () => {
  assert.equal(dollars(0), "$0.00");
  assert.equal(dollars(6), "$0.06");
  assert.equal(dollars(310), "$3.10");
  assert.equal(dollars(1000), "$10.00");
  assert.equal(dollars(123456), "$1,234.56");
  assert.equal(dollars(-5), "$0.00");
  assert.equal(usedLine(310, 1000), "Used this month: $3.10 of $10.00", "the SPEC's words");
});

test("the reset day and the allowance line", () => {
  assert.equal(resetWords("2027-01-01"), "January 1");
  assert.equal(resetWords("2026-12-01"), "December 1");
  assert.equal(allowanceLine(1000, 6, "2027-01-01"), "Allowance: $10.00 a month. Used: $0.06. Resets on January 1.");
});

test("dates in the GUI style", () => {
  assert.equal(dateWords("2026-12-17T15:00:00Z"), "Dec 17, 2026");
});

test("past question badges: answered is done, the rest plainly not answered", () => {
  assert.deepEqual(statusBadge("answered"), { tone: "done", label: "Answered" });
  for (const s of ["refused", "over_allowance", "no_answer", "error", "anything"]) {
    assert.deepEqual(statusBadge(s), { tone: "neutral", label: "Not answered" });
  }
});

test("who sees what", () => {
  assert.equal(canSeeTotal("owner"), true);
  assert.equal(canSeeTotal("office"), true);
  assert.equal(canSeeTotal("tech"), false);
  assert.equal(canSeeUsage("owner"), true);
  assert.equal(canSeeUsage("office"), false);
  assert.equal(canSeeUsage("tech"), false);
});

test("the service's reply: an answer", () => {
  const r = readAskResult({ status: "answered", message: "There are 22.", sql: "select 1", rows: [{ n: 22 }, null], log_id: "x" });
  assert.equal(r.status, "answered");
  assert.equal(r.message, "There are 22.");
  assert.deepEqual(r.rows, [{ n: 22 }]);
});

test("the service's reply: its own refusals pass; anything else is 'not working'", () => {
  assert.equal(readAskResult({ status: "no_answer", message: MESSAGES.nothing }).message, MESSAGES.nothing);
  assert.equal(readAskResult({ status: "refused", message: MESSAGES.tooBig }).message, MESSAGES.tooBig);
  const over = "Your shop has used this month's AI allowance. It resets on January 1. Your admin can see the usage.";
  assert.equal(readAskResult({ status: "over_allowance", message: over }).message, over);
  assert.ok(isServiceMessage(over));
  assert.equal(readAskResult({ status: "error", message: "Traceback: secret stuff" }).message, MESSAGES.broken);
  assert.equal(readAskResult({ status: "weird", message: "x" }).message, MESSAGES.broken);
  assert.equal(readAskResult(null).message, MESSAGES.broken);
  assert.equal(readAskResult({ status: "answered", message: "x" }).message, MESSAGES.broken, "an answer needs its query and rows");
  assert.equal(readAskResult({ status: "refused", message: MESSAGES.rephrase, sql: "select 1", rows: [] }).sql, null, "only answers show a query");
});

test("the allowance message matches the database's sentence", () => {
  assert.ok(migrations.includes("Your shop has used this month's AI allowance. It resets on %. Your admin can see the usage."));
});

test("How I got this: columns and cells", () => {
  assert.deepEqual(rowColumns([{ a: 1, b: 2 }, { b: 3, c: 4 }]), ["a", "b", "c"]);
  assert.deepEqual(rowColumns([]), []);
  assert.equal(cellText(null), "");
  assert.equal(cellText(12), "12");
  assert.equal(cellText({ x: 1 }), '{"x":1}');
});
