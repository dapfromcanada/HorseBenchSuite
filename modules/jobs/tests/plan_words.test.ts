// Slice 5.4 (Derek approved 2026-12-21): the planning words the screens show as the database sends
// them, and the document bucket's limits.
// Run: node --test modules/jobs/tests/plan_words.test.ts   (Node 24 runs .ts as is)

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { isDatabaseMessage, PLAN_WORDS } from "../ui/rules.ts";

// Second exploratory pass #5 (2026-12-31): the permit name limit's sentence is in its own migration.
const MIGRATION = [
  "../db/migrations/20261221100000_jobs_planning.sql",
  "../db/migrations/20261231150000_jobs_explore2_fixes.sql",
]
  .map((f) => readFileSync(new URL(f, import.meta.url), "utf8"))
  .join("\n");
const sql = (m: string) => m.replace(/'/g, "''");

test("every planning word is the database's own, and shown as it comes", () => {
  for (const [key, m] of Object.entries(PLAN_WORDS)) {
    assert.ok(MIGRATION.includes(sql(m)), `${key}: "${m}" is in the migration`);
    assert.ok(isDatabaseMessage(m), `${key} is shown as it comes`);
  }
});

test("the sentences with names and numbers in them", () => {
  for (const m of [
    "WO 2 already waits for WO 4, so WO 4 can't wait for WO 2.",
    "WO 4 already waits for WO 2.",
    "Building permit already covers WO 1.",
    "This job is done and can't be changed.",
  ]) {
    assert.ok(isDatabaseMessage(m), m);
  }
  assert.ok(MIGRATION.includes("'WO % already waits for WO %, so WO % can''t wait for WO %.'"), "the loop sentence");
  assert.ok(MIGRATION.includes("'WO % already waits for WO %.'"), "the once-each sentence");
  assert.ok(MIGRATION.includes("'% already covers WO %.'"), "the permit sentence");
  assert.ok(!isDatabaseMessage("permission denied for table work_orders"), "a raw database error is never shown as is");
});

test("the bucket's limits are the screen's", () => {
  assert.match(MIGRATION, /array\['application\/pdf', 'image\/jpeg', 'image\/png'\], 20971520/);
});
