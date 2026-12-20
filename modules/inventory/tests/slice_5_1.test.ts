// Phase 5 slice 5.1: roles and switches (SPEC, Derek 2026-12-19). Run: node --test modules/inventory/tests/slice_5_1.test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { isDatabaseMessage, jobPartsButtons, partActions } from "../ui/rules.ts";

const migrations = readdirSync(new URL("../db/migrations/", import.meta.url))
  .filter((f) => f.endsWith(".sql"))
  .map((f) => readFileSync(new URL(`../db/migrations/${f}`, import.meta.url), "utf8"))
  .join("\n");

test("an office person switched off: the stock sentence is shown as the database writes it", () => {
  assert.equal(isDatabaseMessage("You can't change stock. Ask an admin to turn it on for you."), true);
  assert.match(migrations, /You can''t change stock\. Ask an admin to turn it on for you\./);
});

test("the checks the SPEC names ask foundation_caller_can", () => {
  assert.match(migrations, /foundation_caller_can\('stock'\)/);
  assert.match(migrations, /foundation_caller_can\('see_sale_prices'\)/);
  assert.match(migrations, /foundation_caller_can\('see_cost'\)/);
});

test("Part page: a tech with stock on gets Count and Receive, not Archive or Edit", () => {
  assert.deepEqual(partActions({ archived: false, canChange: false, canStock: true }), ["count", "receive"]);
});

test("Part page: an office person with stock off gets Archive and Edit, not Count or Receive", () => {
  assert.deepEqual(partActions({ archived: false, canChange: true, canStock: false }), ["archive", "edit"]);
});

test("Part page: an archived part still offers only Bring back, to the office only", () => {
  assert.deepEqual(partActions({ archived: true, canChange: true, canStock: false }), ["bringBack"]);
  assert.deepEqual(partActions({ archived: true, canChange: false, canStock: true }), []);
});

test("Job Parts tab: the buttons follow stock", () => {
  assert.deepEqual(jobPartsButtons("open", true, false), { add: true, ret: true, use: true });
  assert.deepEqual(jobPartsButtons("open", false, false), { add: false, ret: false, use: false });
});
