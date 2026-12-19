// Click-through pass 3 (Derek approved 2026-12-19).
import { test } from "node:test";
import assert from "node:assert/strict";
import { canVoid, isDatabaseMessage } from "../ui/rules.ts";

test("1: Void is offered only on an approved invoice with no payment on it", () => {
  assert.equal(canVoid({ status: "approved", paid_cents: 0 }), true);
  assert.equal(canVoid({ status: "approved", paid_cents: 24860 }), false);
  assert.equal(canVoid({ status: "approved", paid_cents: 1 }), false);
  assert.equal(canVoid({ status: "draft", paid_cents: 0 }), false);
  assert.equal(canVoid({ status: "void", paid_cents: 0 }), false);
});

test("2: the job refusal is shown word for word", () => {
  assert.equal(isDatabaseMessage("That job isn't in this business."), true);
});
