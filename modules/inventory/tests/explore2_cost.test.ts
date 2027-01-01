// Second exploratory pass #2 (overseer 2026-12-31): with "See part cost" Off the part form has no
// Cost field and its save leaves cost out entirely.
// Run: node --test modules/inventory/tests/explore2_cost.test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { checkPart, type PartInput } from "../ui/rules.ts";

const input: PartInput = {
  partNumber: "BELT-5V1000", name: "Wedge belt 5V1000", category: "", unit: "each",
  cost: "", price: "52.00", barcode: "", reorderLevel: "4",
};

test("a person who sees cost saves it (an empty Cost is 0)", () => {
  const c = checkPart({ ...input, cost: "26.50" });
  assert.equal(c.row?.cost_cents, 2650);
  assert.equal(checkPart(input).row?.cost_cents, 0);
});

test("#2: a person who can't see cost saves no cost at all", () => {
  const c = checkPart(input, false);
  assert.ok(c.row);
  assert.equal(c.row.price_cents, 5200);
  assert.ok(!("cost_cents" in c.row), "cost_cents is left out of the save");
});

test("#2: and a Cost she can't see is never checked", () => {
  const c = checkPart({ ...input, cost: "not money" }, false);
  assert.equal(c.problems.cost, undefined);
  assert.ok(c.row);
});