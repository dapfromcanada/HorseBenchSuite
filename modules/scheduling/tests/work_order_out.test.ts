// Slice 5.3: the recall question per work order (modules/scheduling/ui/rules.ts), and that the
// refusal it can meet is written word for word in the database's migration.
// Run: node --test modules/scheduling/tests/work_order_out.test.ts   (Node 24 runs .ts as is)

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { recallQuestion, recallWorkOrderQuestion } from "../ui/rules.ts";

const migration = readFileSync(new URL("../db/migrations/20261220180000_scheduling_work_order_out.sql", import.meta.url), "utf8");

test("work order 2 and up: the question names the work order", () => {
  assert.equal(recallWorkOrderQuestion(2, 1356, "Tom Kowalczyk"), "Recall work order 2 of job 1356 from Tom Kowalczyk's tablet?");
});

test("work order 1 is the job: today's question, word for word", () => {
  assert.equal(recallWorkOrderQuestion(1, 1356, "Tom Kowalczyk"), recallQuestion(1356, "Tom Kowalczyk"));
  assert.equal(recallWorkOrderQuestion(1, 1356, "Tom Kowalczyk"), "Recall job 1356 from Tom Kowalczyk's tablet?");
});

test("the database says the same words", () => {
  assert.ok(migration.includes("This work order isn''t out on a tablet."));
  assert.ok(migration.includes("Say why you''re recalling it."));
});
