// Phase 5 slice 5.1: the billing permission. An office person switched off is refused at the
// database; the screen shows that sentence word for word.
import { test } from "node:test";
import assert from "node:assert/strict";
import { isDatabaseMessage } from "../ui/rules.ts";

test("the billing-off refusal is shown word for word", () => {
  assert.equal(isDatabaseMessage("You can't work on invoices. Ask an admin to turn it on for you."), true);
});
