// A void invoice's Record payment and Add line / Change line addresses say why instead of the
// form (Derek approved the words 2026-12-18, DECISIONS).
import { test } from "node:test";
import assert from "node:assert/strict";
import { lineBlocked, paymentBlocked } from "../ui/rules.ts";

test("a void invoice's Record payment page says it can't be changed", () => {
  assert.equal(paymentBlocked("void"), "A void invoice can't be changed.");
});

test("a void invoice's Add line / Change line pages say it can't be changed", () => {
  assert.equal(lineBlocked("void"), "A void invoice can't be changed.");
});
