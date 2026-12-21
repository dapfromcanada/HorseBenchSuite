// Slice 5.4 part 2 (Derek approved 2026-12-21): the vendor words the screens show as the database
// sends them.
// Run: node --test modules/jobs/tests/vendor_words.test.ts   (Node 24 runs .ts as is)

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { isDatabaseMessage, VENDOR_WORDS } from "../ui/rules.ts";

const OURS = readFileSync(new URL("../db/migrations/20261221120000_jobs_vendors.sql", import.meta.url), "utf8");
const CUSTOMERS = readFileSync(new URL("../../customers/db/migrations/20261221030000_customers_vendors.sql", import.meta.url), "utf8");
const sql = (m: string) => m.replace(/'/g, "''");

test("every vendor word is the database's own, and shown as it comes", () => {
  for (const [key, m] of Object.entries(VENDOR_WORDS)) {
    assert.ok(OURS.includes(sql(m)) || CUSTOMERS.includes(sql(m)), `${key}: "${m}" is in a migration`);
    assert.ok(isDatabaseMessage(m), `${key} is shown as it comes`);
  }
  assert.ok(isDatabaseMessage("Old Paving is archived. Bring it back first."), "customers' archived vendor sentence");
});

test("the two vendor warnings are the SPEC's", () => {
  assert.ok(OURS.includes("'Pick the vendor for this outside work.'"));
  assert.ok(OURS.includes("format('%s''s quote was good until %s.'"));
});
