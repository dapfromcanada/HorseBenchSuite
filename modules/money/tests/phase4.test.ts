// money's screen words for the Phase 4 fixes X1 to X3 (Derek 2026-12-18): the database's refusals
// are shown as they are, not as "something went wrong".
// Run: node --test modules/money/tests/phase4.test.ts   (Node 24 runs .ts as is)

import assert from "node:assert/strict";
import { test } from "node:test";
import { isDatabaseMessage } from "../ui/rules.ts";

test("X1: the refusal to void a paid invoice is shown", () => {
  assert.equal(isDatabaseMessage("This invoice has a payment on it, so it can't be voided."), true);
});

test("X2: the refusal of a used next number is shown, with any number", () => {
  assert.equal(isDatabaseMessage("Invoice numbers already go up to 2326. Choose a number above 2326."), true);
  assert.equal(isDatabaseMessage("Invoice numbers already go up to 7. Choose a number above 7."), true);
  assert.equal(isDatabaseMessage("Invoice numbers already go up to. Choose a number above."), false);
});

test("X3: the refusal of a future payment date is shown", () => {
  assert.equal(isDatabaseMessage("The payment date can't be in the future."), true);
});
