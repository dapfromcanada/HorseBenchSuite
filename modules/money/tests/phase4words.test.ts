// Phase 4 wording batch (DECISIONS 2026-12-18, X9; explore pass 2 "Confusing words" 3, 4 and 8).
// Each screen decides what to show before it shows a form; these are those decisions.
import { test } from "node:test";
import assert from "node:assert/strict";
import { lineBlocked, notFoundWords, paymentBlocked } from "../ui/rules.ts";

test("3: a draft's Record payment page says approve first instead of the form", () => {
  assert.equal(paymentBlocked("draft"), "Approve the invoice before recording a payment.");
  assert.equal(paymentBlocked("approved"), null);
});

test("4: an approved invoice's Add line / Change line pages say it can't be changed", () => {
  assert.equal(lineBlocked("approved"), "An approved invoice can't be changed. Void it and make a new one.");
  assert.equal(lineBlocked("draft"), null);
});

test("8: a tech is told only the office can see invoices, on every invoice address", () => {
  assert.equal(notFoundWords(false, "We couldn't find that invoice."), "Only the office can see invoices.");
  assert.equal(notFoundWords(false, "We couldn't find that line."), "Only the office can see invoices.");
  assert.equal(notFoundWords(true, "We couldn't find that invoice."), "We couldn't find that invoice.");
  assert.equal(notFoundWords(true, "We couldn't find that line."), "We couldn't find that line.");
});
