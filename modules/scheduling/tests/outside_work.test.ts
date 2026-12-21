// Slice 5.4: the schedule's Person column for outside and client work, every warning in one list
// (modules/scheduling/ui/rules.ts), and the refusal written word for word in the migration.
// Run: node --test modules/scheduling/tests/outside_work.test.ts   (Node 24 runs .ts as is)

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { allWarnings, workOrderWho } from "../ui/rules.ts";

const migration = readFileSync(new URL("../db/migrations/20261221140000_scheduling_outside_work.sql", import.meta.url), "utf8");

test("who does it: ours is the supervisor, outside the vendor, client 'Client'", () => {
  assert.equal(workOrderWho("ours", "Tom Kowalczyk", null), "Tom Kowalczyk");
  assert.equal(workOrderWho("ours", null, null), "");
  assert.equal(workOrderWho("outside", null, "Bayview Concrete"), "Bayview Concrete");
  assert.equal(workOrderWho("outside", null, null), "");
  assert.equal(workOrderWho("client", null, null), "Client");
});

test("warnings: certification ones as they are, then jobs' others with 'Warning: ' in front", () => {
  assert.deepEqual(allWarnings([], []), []);
  assert.deepEqual(allWarnings(["Warning: Nobody on work order 4 holds Welding."], ["Building permit isn't approved yet."]), [
    "Warning: Nobody on work order 4 holds Welding.",
    "Warning: Building permit isn't approved yet.",
  ]);
});

test("the database says the spec's words", () => {
  assert.ok(migration.includes("Outside and client work orders aren''t done on our tablets. Mark it done here."));
});
