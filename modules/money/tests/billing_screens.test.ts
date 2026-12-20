// Phase 5 slice 5.1 follow-up: money's screens ask the billing permission (overseer 2026-12-19).
import { test } from "node:test";
import assert from "node:assert/strict";
import { MESSAGES, notFoundWords, refusalWords, roleCanBill } from "../ui/rules.ts";

test("before the database answers, the role's built-in default is used (no switches: same as today)", () => {
  assert.equal(roleCanBill("owner"), true);
  assert.equal(roleCanBill("office"), true);
  assert.equal(roleCanBill("tech"), false);
  assert.equal(roleCanBill(null), false);
});

test("someone without billing is told why: an office person switched off, or anyone else", () => {
  assert.equal(refusalWords(true), "You can't work on invoices. Ask an admin to turn it on for you.");
  assert.equal(refusalWords(false), "Only the office can see invoices.");
  assert.equal(refusalWords(true), MESSAGES.billingOff);
});

test("an invoice address that loads nothing", () => {
  assert.equal(notFoundWords(true, "We couldn't find that invoice.", true), "We couldn't find that invoice.");
  assert.equal(notFoundWords(false, "We couldn't find that invoice.", true), MESSAGES.billingOff);
  assert.equal(notFoundWords(false, "We couldn't find that invoice.", false), MESSAGES.officeOnly);
  assert.equal(notFoundWords(false, "We couldn't find that invoice."), MESSAGES.officeOnly);
});
