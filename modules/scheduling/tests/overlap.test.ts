// Slice 5.9: the overlap warning's words in the migration, and how the schedule lists it
// (certifications first, then overlaps, then jobs' other warnings, each with "Warning: " in front).
// Run: node --test modules/scheduling/tests/overlap.test.ts   (Node 24 runs .ts as is)

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { allWarnings } from "../ui/rules.ts";

const migration = readFileSync(new URL("../db/migrations/20261227120000_scheduling_no_day_certs.sql", import.meta.url), "utf8");

test("the database says the spec's sentence", () => {
  assert.ok(migration.includes("'%s is also on Job %s · WO %s from %s to %s.'"));
  assert.ok(migration.includes("'FMHH12:MI AM'"), "9:00 AM, not 09:00");
});

test("the schedule's list: certifications, then overlaps, then the others", () => {
  assert.deepEqual(
    allWarnings(["Warning: Nobody on this work order holds Welding on Dec 24."], [
      "Sofia Duarte is also on Job 1347 · WO 2 from 9:00 AM to 11:00 AM.",
      "Building permit isn't approved yet.",
    ]),
    [
      "Warning: Nobody on this work order holds Welding on Dec 24.",
      "Warning: Sofia Duarte is also on Job 1347 · WO 2 from 9:00 AM to 11:00 AM.",
      "Warning: Building permit isn't approved yet.",
    ],
  );
});
