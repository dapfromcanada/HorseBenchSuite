// Slice 6.3 (overseer 2026-12-31): a part's History shows the stock a production order took or made.
// Run: node --test modules/inventory/tests/production_stock.test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { isDatabaseMessage, MOVE_WORDS, moveQtyWords, productionWords } from "../ui/rules.ts";

test("the two production kinds have History words", () => {
  assert.equal(MOVE_WORDS.make_out, "Used to make");
  assert.equal(MOVE_WORDS.make_in, "Made");
});

test("a part used to make something lowers on hand; a made part raises it", () => {
  assert.equal(moveQtyWords("make_out", 4, "each"), "-4");
  assert.equal(moveQtyWords("make_in", 2, "each"), "+2");
  assert.equal(moveQtyWords("make_out", 2.5, "L"), "-2.5 L");
});

test("the order number shows with the move", () => {
  assert.equal(productionWords({ production_order_no: 5001 }), "Production order 5001");
  assert.equal(productionWords({ production_order_no: null }), null);
  assert.equal(productionWords({}), null);
});

test("the database's refusals show as they are", () => {
  assert.ok(isDatabaseMessage("You can't finish this: X6-P1 is short by 1."));
  assert.ok(isDatabaseMessage("A done order can't change."));
});