// Slice 5.6: billing in steps, the screens' rules (SPEC "Slice 5.6", spec draft "Screens").
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  differenceWords,
  invoiceKindBadge,
  isDatabaseMessage,
  KIND_WORDS,
  lineIsWorkedOut,
  OUTSIDE_HOW,
  parsePercent,
  printTitle,
  STEP_MESSAGES,
  stepAmount,
} from "../ui/rules.ts";

test("badges: Deposit, Progress 1, Final; nothing for an invoice from a job with no quote", () => {
  assert.equal(invoiceKindBadge({ kind: "deposit", sequence: null, is_final: false }), "Deposit");
  assert.equal(invoiceKindBadge({ kind: "progress", sequence: 1, is_final: false }), "Progress 1");
  assert.equal(invoiceKindBadge({ kind: "job", sequence: null, is_final: true }), "Final");
  assert.equal(invoiceKindBadge({ kind: "job", sequence: null, is_final: false }), null);
  // Rows read before 5.6 have no kind at all.
  assert.equal(invoiceKindBadge({}), null);
});

test("print titles: Deposit invoice, Progress invoice 1, Invoice", () => {
  assert.equal(printTitle({ kind: "deposit", sequence: null, number: 2045 }), "Deposit invoice 2045");
  assert.equal(printTitle({ kind: "progress", sequence: 1, number: 2046 }), "Progress invoice 1 (2046)");
  assert.equal(printTitle({ kind: "job", sequence: null, number: 2047 }), "Invoice 2047");
  assert.equal(printTitle({ kind: "job", sequence: null, number: null }), "Draft invoice");
});

test("quoted vs actual: over-quote amounts in plain words, not colour alone", () => {
  assert.equal(differenceWords(120000, "CAD"), "$1,200.00 over");
  assert.equal(differenceWords(-30000, "CAD"), "$300.00 under");
  assert.equal(differenceWords(0, "CAD"), "On quote");
  assert.equal(differenceWords(null, "CAD"), "—");
});

test("a deposit or progress amount: dollars, or a percent from 0.01 to 100", () => {
  assert.deepEqual(stepAmount("amount", "5385.00"), { amount_cents: 538500, percent: null });
  assert.deepEqual(stepAmount("percent", "30"), { amount_cents: null, percent: 30 });
  assert.deepEqual(stepAmount("percent", "33.33%"), { amount_cents: null, percent: 33.33 });
  assert.equal(stepAmount("percent", "0").error, STEP_MESSAGES.percentRange);
  assert.equal(stepAmount("percent", "100.01").error, STEP_MESSAGES.percentRange);
  assert.equal(stepAmount("percent", "abc").error, STEP_MESSAGES.percentRange);
  assert.equal(stepAmount("amount", "0").error, "Enter more than 0.");
  assert.equal(stepAmount("amount", "12.345").error, "Enter an amount like 110.00.");
  assert.equal(parsePercent("12.5"), 12.5);
  assert.equal(parsePercent("12.555"), null);
});

test("worked-out lines can't be changed on the invoice page", () => {
  for (const k of ["quoted", "change_order", "outside", "less_billed"]) assert.equal(lineIsWorkedOut(k), true, k);
  for (const k of ["labour", "part", "other"]) assert.equal(lineIsWorkedOut(k), false, k);
  assert.equal(KIND_WORDS.less_billed, "Less");
  assert.equal(KIND_WORDS.change_order, "Change order");
});

test("outside billing choices", () => {
  assert.deepEqual(
    OUTSIDE_HOW.map((o) => o.label),
    ["At cost", "Markup", "Customer pays"],
  );
});

test("the database's 5.6 sentences are shown word for word", () => {
  for (const m of Object.values(STEP_MESSAGES)) assert.equal(isDatabaseMessage(m), true, m);
  for (const m of [
    "Job 1050 has no quote, so it can't have a deposit or progress invoice.",
    "Job 1050 is cancelled.",
    "Job 1050 already has its final invoice.",
    "Job 1050 already has a draft deposit invoice.",
    "Job 1050 already has deposit invoice 2045.",
    "That would bill $695.00 more than the agreed $21,150.00.",
    "Deposit invoice draft for job 1050 is still open. Approve or delete it first.",
    "Progress invoice 2 draft for job 1050 is still open. Approve or delete it first.",
    "Choose how to bill outside work order 1: Pour slab.",
    "Enter the actual cost of outside work order 1: Pour slab.",
    "Invoice 2046 was voided. Delete this draft and make it again.",
    "Invoice 2047 subtracts this one. Void invoice 2047 first.",
  ]) {
    assert.equal(isDatabaseMessage(m), true, m);
  }
  assert.equal(isDatabaseMessage("Invoice 2047 subtracts this one. Void invoice 2048 first."), false);
});
