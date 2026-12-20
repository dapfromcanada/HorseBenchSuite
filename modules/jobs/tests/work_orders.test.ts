// Slice 5.2 (work orders) and slice 5.1 (switches): the screens' words are the database's own.
// Run: node --test modules/jobs/tests/work_orders.test.ts   (Node 24 runs .ts as is)
//
// Every sentence the Work order screens show as is must be in the migration that raises it, and
// the screens must recognise the database's sentences with names and numbers in them.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { isDatabaseMessage, SWITCH_WORDS, WORK_ORDER_WORDS, workOrderName } from "../ui/rules.ts";

const WORK_ORDERS = readFileSync(new URL("../db/migrations/20261220101500_jobs_work_orders.sql", import.meta.url), "utf8");
const SWITCHES = readFileSync(new URL("../db/migrations/20261219213100_jobs_permissions.sql", import.meta.url), "utf8");
const sql = (m: string) => m.replaceAll("'", "''");

test("each work order sentence is the database's own", () => {
  for (const [key, m] of Object.entries(WORK_ORDER_WORDS)) {
    assert.ok(WORK_ORDERS.includes(sql(m)), `${key}: "${m}" is in the work orders migration`);
    assert.ok(isDatabaseMessage(m), `${key} is shown as is`);
  }
});

test("each switch sentence is the database's own", () => {
  for (const [key, m] of Object.entries(SWITCH_WORDS)) {
    assert.ok(SWITCHES.includes(sql(m)), `${key}: "${m}" is in the slice 5.1 migration`);
    assert.ok(isDatabaseMessage(m), `${key} is shown as is`);
  }
});

test("sentences with numbers and names are recognised; look-alikes are not", () => {
  assert.ok(isDatabaseMessage("Work order 3, Clean up, isn't done yet. Mark it done or cancel it first."));
  assert.ok(isDatabaseMessage("Work orders 2 and 3 aren't done yet. Mark them done or cancel them first."));
  assert.ok(isDatabaseMessage("Work orders 2, 3 and 4 aren't done yet. Mark them done or cancel them first."));
  assert.ok(isDatabaseMessage("This work order already needs Forklift."));
  assert.equal(isDatabaseMessage("Work order three isn't done yet."), false);
  assert.equal(isDatabaseMessage("duplicate key value violates unique constraint \"work_orders_number_key\""), false);
});

test("the done-rule sentences in the database have the shapes the screens expect", () => {
  assert.ok(WORK_ORDERS.includes("Work order %, %, isn''t done yet. Mark it done or cancel it first."));
  assert.ok(WORK_ORDERS.includes("Work orders % and % aren''t done yet. Mark them done or cancel them first."));
  assert.ok(WORK_ORDERS.includes("This work order already needs %."));
});

test("a work order's name", () => {
  assert.equal(workOrderName(2), "Work order 2");
});
