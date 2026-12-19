// Phase 4 wording (Derek, DECISIONS 2026-12-18, X9). Run: node --test modules/inventory/tests/phase4_words.test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { isDatabaseMessage, partActions } from "../ui/rules.ts";

const migrations = readdirSync(new URL("../db/migrations/", import.meta.url))
  .filter((f) => f.endsWith(".sql"))
  .map((f) => readFileSync(new URL(`../db/migrations/${f}`, import.meta.url), "utf8"))
  .join("\n");

test("a duplicate location's sentence is shown as the database writes it", () => {
  assert.equal(isDatabaseMessage("There's already a location called Van 1."), true);
  assert.equal(isDatabaseMessage("There's already a location called Shop."), true);
  assert.match(migrations, /There''s already a location called %\./);
});

test("an archived part's sentence is shown as the database writes it", () => {
  assert.equal(isDatabaseMessage("SK-220 is archived. Bring it back first."), true);
  assert.match(migrations, /% is archived\. Bring it back first\./);
});

test("the database's own words are still never shown", () => {
  assert.equal(isDatabaseMessage('duplicate key value violates unique constraint "inventory_locations_name_key"'), false);
});

test("Part page buttons: an archived part offers Bring back only", () => {
  assert.deepEqual(partActions({ archived: true, canChange: true }), ["bringBack"]);
});

test("Part page buttons: a part in use offers Archive, Edit, Count and Receive", () => {
  assert.deepEqual(partActions({ archived: false, canChange: true }), ["archive", "edit", "count", "receive"]);
});

test("Part page buttons: a tech gets none, archived or not", () => {
  assert.deepEqual(partActions({ archived: false, canChange: false }), []);
  assert.deepEqual(partActions({ archived: true, canChange: false }), []);
});
