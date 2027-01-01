// Second exploratory pass #2, the part import (overseer 2026-12-31; words approved): when the person
// can't see part cost, the import leaves costs out and says so.
// Run: node --test modules/inventory/tests/explore2_import_cost.test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { importCostNote, SCREEN_WORDS } from "../ui/rules.ts";

const withCost = [{ part_number: "A", cost: "12.50" }, { part_number: "B", cost: "" }];
const noCost = [{ part_number: "A", cost: "" }, { part_number: "B" }];

test("the approved sentence", () => {
  assert.equal(SCREEN_WORDS.importCostsLeftOut, "Costs were left out because you can't see part cost.");
});

test("shown when the person can't see cost and the file has a cost", () => {
  assert.equal(importCostNote(false, withCost), "Costs were left out because you can't see part cost.");
});

test("not shown when there was no cost to leave out, or the person sees cost", () => {
  assert.equal(importCostNote(false, noCost), null);
  assert.equal(importCostNote(true, withCost), null);
});