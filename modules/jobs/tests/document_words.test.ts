// Slice 5.4 (Derek approved 2026-12-21): the tablet's Documents tab says the same no-signal sentence
// as shell's offline store throws, word for word.
// Run: node --test modules/jobs/tests/document_words.test.ts   (Node 24 runs .ts as is)

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { DOCUMENT_WORDS } from "../ui/rules.ts";

const STORE = readFileSync(new URL("../../../apps/web/src/lib/offline/store.ts", import.meta.url), "utf8");

test("the no-signal sentence is the offline store's own", () => {
  assert.ok(STORE.includes(`DOCUMENT_NO_SIGNAL = ${JSON.stringify(DOCUMENT_WORDS.noSignal)}`), "store.ts has the same sentence");
});

test("a kept file says On tablet", () => {
  assert.equal(DOCUMENT_WORDS.onTablet, "On tablet");
});
