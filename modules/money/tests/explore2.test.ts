// Second exploratory pass (2026-12-31): #1 the amount limit on the quote form, #5 the title limit, #12 the printed
// quote's total, #14 the permits in the Make job question, #16 the print pages' browser titles.
// Words approved by the overseer.
import { test } from "node:test";
import assert from "node:assert/strict";
import * as rules from "../ui/rules.ts";

const TOO_BIG = "Enter an amount up to 999,999.99.";
const TOO_LONG = "Keep the title to 120 characters or fewer.";

test("#1: an amount above 999,999.99 is stopped on the form, in plain words", () => {
  for (const typed of ["99999999999", "21474837", "1000000", "1,000,000.00"]) {
    assert.equal(rules.amountError(typed, true), TOO_BIG, typed);
    assert.equal(rules.amountError(typed, false), TOO_BIG, `${typed}, optional`);
  }
  for (const typed of ["999999.99", "999,999.99", "9030", "0"]) assert.equal(rules.amountError(typed, true), null, typed);
});

test("#1: an amount that isn't one, or a missing one, keeps its own words", () => {
  for (const typed of ["abc", "-1", "1.234"]) assert.equal(rules.amountError(typed, true), "Enter an amount like 110.00.", typed);
  assert.equal(rules.amountError(" ", true), "Enter an amount like 110.00.");
  assert.equal(rules.amountError(" ", false), null, "an optional amount may be empty");
});

test("#5: a quote's title is at most 120 characters, spaces around it not counted", () => {
  assert.equal(rules.quoteTitleError("  "), "Give it a title.");
  assert.equal(rules.quoteTitleError("a".repeat(120)), null);
  assert.equal(rules.quoteTitleError(`  ${"a".repeat(120)}  `), null);
  assert.equal(rules.quoteTitleError("a".repeat(121)), TOO_LONG);
  assert.equal(rules.quoteTitleError("🔧".repeat(120)), null, "counted as the database counts them");
});

test("#1, #5: the database's two sentences are shown word for word", () => {
  assert.ok(rules.isDatabaseMessage(TOO_BIG));
  assert.ok(rules.isDatabaseMessage(TOO_LONG));
});

test("#12: the printed total is before tax; a business that charges no tax has no tax words", () => {
  assert.deepEqual(rules.printQuoteTotal(true, "HST"), { label: "Total before tax", tax: "HST is added on the invoice." });
  assert.deepEqual(rules.printQuoteTotal(null, "HST"), { label: "Total before tax", tax: "HST is added on the invoice." });
  // The business's own tax: Other Shop charges GST. Not set up, or hidden from this person: no name to say.
  assert.deepEqual(rules.printQuoteTotal(true, "GST"), { label: "Total before tax", tax: "GST is added on the invoice." });
  assert.deepEqual(rules.printQuoteTotal(true, null), { label: "Total before tax", tax: "Tax is added on the invoice." });
  assert.deepEqual(rules.printQuoteTotal(false, null), { label: "Total", tax: null });
});

test("#14: the Make job question says the permits too", () => {
  assert.equal(rules.makeJobMessage(2, 1), "The job gets 2 work orders, open, with no day yet, and 1 permit, needed.");
  assert.equal(rules.makeJobMessage(2, 2), "The job gets 2 work orders, open, with no day yet, and 2 permits, needed.");
  assert.equal(rules.makeJobMessage(2, 0), "The job gets 2 work orders, open, with no day yet.");
  assert.equal(rules.makeJobMessage(1, 0), "The job gets 1 work order, open, with no day yet.");
  assert.equal(rules.makeJobMessage(0, 0), "The job gets work order 1, titled after the quote.");
  assert.equal(rules.makeJobMessage(0, 1), "The job gets work order 1, titled after the quote, and 1 permit, needed.");
});

test("#16: a printed quote's or change order's heading", () => {
  assert.equal(rules.quotePrintTitle("quote", "Q-1004"), "Quote Q-1004");
  assert.equal(rules.quotePrintTitle("change_order", "CO-1"), "Change order CO-1");
});
