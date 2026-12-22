// Slice 5.5: quotes and change orders, the screens' rules (SPEC "Slice 5.5", spec draft "Screens").
import { test } from "node:test";
import assert from "node:assert/strict";
import { isDatabaseMessage, QUOTE_MESSAGES } from "../ui/rules.ts";
import {
  matchesQuoteSearch,
  QUOTE_STATUS_BADGE,
  quoteButtons,
  quoteLabel,
  changeOrderLabel,
  openQuoteWords,
  STYLE_WORDS,
} from "../ui/quoteRules.ts";

test("labels: Q-2031 and CO-1", () => {
  assert.equal(quoteLabel(2031), "Q-2031");
  assert.equal(changeOrderLabel(1), "CO-1");
});

test("the three styles", () => {
  assert.deepEqual(Object.keys(STYLE_WORDS), ["one_line", "time_and_materials", "full"]);
  assert.equal(STYLE_WORDS.time_and_materials, "Time and materials");
});

test("every status has a badge", () => {
  for (const s of ["draft", "approved", "accepted", "declined"]) assert.ok(QUOTE_STATUS_BADGE[s], s);
});

const all = { canQuote: true, canApprove: true };

test("buttons by status: draft", () => {
  assert.deepEqual(quoteButtons({ status: "draft", job_id: null }, all, false), ["delete", "approve", "print", "copy"]);
  assert.deepEqual(quoteButtons({ status: "draft", job_id: null }, { canQuote: true, canApprove: false }, false), ["delete", "print", "copy"]);
});

test("buttons by status: approved, accepted, declined", () => {
  assert.deepEqual(quoteButtons({ status: "approved", job_id: null }, all, false), ["answer", "print", "copy"]);
  assert.deepEqual(quoteButtons({ status: "accepted", job_id: null }, all, false), ["make_job", "print", "copy"]);
  assert.deepEqual(quoteButtons({ status: "accepted", job_id: "j" }, all, false), ["print", "copy"]);
  assert.deepEqual(quoteButtons({ status: "declined", job_id: null }, all, false), ["print", "copy"]);
});

test("a change order: no Make job, no Copy", () => {
  assert.deepEqual(quoteButtons({ status: "accepted", job_id: null }, all, true), ["print"]);
  assert.deepEqual(quoteButtons({ status: "draft", job_id: null }, all, true), ["delete", "approve", "print"]);
});

test("without quotes: no buttons at all", () => {
  assert.deepEqual(quoteButtons({ status: "draft", job_id: null }, { canQuote: false, canApprove: true }, false), []);
});

test("search: number or customer or title", () => {
  const q = { number: 2031, customer_name: "Acme Tooling", title: "Move a CNC lathe" };
  assert.equal(matchesQuoteSearch(q, ""), true);
  assert.equal(matchesQuoteSearch(q, "2031"), true);
  assert.equal(matchesQuoteSearch(q, "q-2031"), true);
  assert.equal(matchesQuoteSearch(q, "acme"), true);
  assert.equal(matchesQuoteSearch(q, "lathe"), true);
  assert.equal(matchesQuoteSearch(q, "slab"), false);
});

test("the database's quote sentences are shown word for word", () => {
  for (const m of Object.values(QUOTE_MESSAGES)) assert.equal(isDatabaseMessage(m), true, m);
  assert.equal(isDatabaseMessage("Q-2031 already has job 1050."), true);
  assert.equal(isDatabaseMessage("This quote already has job 1050."), true);
  assert.equal(isDatabaseMessage("Job 1050 is done. A change order can't be added."), true);
  assert.equal(isDatabaseMessage("Q-2031 was good until 2027-01-15."), true);
});

// Bug (jobs, 2026-12-21): the Job page's Change orders tab read "Open Q-Q-1001". money_job_agreed_v1's
// quote_number is already the label.
test("the Change orders tab links to the quote as Open Q-1001", () => {
  assert.equal(openQuoteWords("Q-1001"), "Open Q-1001");
});
