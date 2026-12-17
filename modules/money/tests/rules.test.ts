// money's screen words (modules/money/ui/rules.ts), from the exploratory pass 2026-12-12.
// Run: node --test modules/money/tests/rules.test.ts   (Node 24 runs .ts as is)

import assert from "node:assert/strict";
import { test } from "node:test";
import { printBlocked, savedSettingsWords } from "../ui/rules.ts";

test("E9: a draft can't be printed, and the page says why (not 'couldn't find')", () => {
  assert.equal(printBlocked("draft"), "This invoice is a draft. Approve it before printing.");
  assert.equal(printBlocked("approved"), null);
  assert.equal(printBlocked("void"), null);
});

test("E14: settings saved with the number as typed say just 'Saved.'", () => {
  assert.equal(savedSettingsWords(2329, 2329), "Saved.");
  assert.equal(savedSettingsWords(null, null), "Saved.");
});

test("E14: a next number already used says so, with the number that will be given", () => {
  assert.equal(savedSettingsWords(2300, 2328), "Saved. Invoice 2300 is already used, so the next invoice will be 2328.");
});
