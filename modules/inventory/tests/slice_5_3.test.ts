// Slice 5.3: parts per work order (SPEC, Derek 2026-12-20). Run: node --test modules/inventory/tests/slice_5_3.test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { isDatabaseMessage, jobParts, SCREEN_WORDS, workOrderPartsButton, type JobMove } from "../ui/rules.ts";

const migrations = readdirSync(new URL("../db/migrations/", import.meta.url))
  .filter((f) => f.endsWith(".sql"))
  .map((f) => readFileSync(new URL(`../db/migrations/${f}`, import.meta.url), "utf8"))
  .join("\n");

test("Put parts on this work order: stock, not out, open or scheduled", () => {
  assert.equal(workOrderPartsButton("open", true, false), true);
  assert.equal(workOrderPartsButton("scheduled", true, false), true);
  assert.equal(workOrderPartsButton("open", false, false), false, "no stock");
  assert.equal(workOrderPartsButton("open", true, true), false, "out on a tablet");
  assert.equal(workOrderPartsButton("done", true, false), false);
  assert.equal(workOrderPartsButton("cancelled", true, false), false);
});

test("the new database sentences are shown as the database writes them", () => {
  for (const m of [
    "Only 1 of WO-SK is on this work order.",
    "Only 2 of WO-SK are on this work order.",
    "This work order is done. Parts can't be added now.",
    "This work order is cancelled. Parts can't be added now.",
    "That work order isn't on this job.",
    "This work order is out on Tom Kowalczyk's tablet. Recall it first.",
  ]) {
    assert.equal(isDatabaseMessage(m), true, m);
  }
  assert.match(migrations, /Only % of % % on this work order\./);
  assert.match(migrations, /This work order is done\. Parts can''t be added now\./);
  assert.match(migrations, /That work order isn''t on this job\./);
});

test("the screen words", () => {
  assert.equal(SCREEN_WORDS.putParts, "Put parts on this work order");
  assert.equal(SCREEN_WORDS.noWorkOrderParts, "No parts on this work order yet.");
});

test("a work order's moves add up like a job's", () => {
  const base = { job_id: "j", part_number: "WO-SK", name: "Skate", unit: "each", price_cents: 4000, currency: "CAD",
    location_id: "l", location_name: "Shop", checkin_id: null, needs_review: false, at: "2026-12-20", work_order_id: "w2" };
  const moves: JobMove[] = [
    { ...base, move_id: "1", kind: "allocate", item_id: "i", qty: 2 },
    { ...base, move_id: "2", kind: "use", item_id: "i", qty: 1 },
    { ...base, move_id: "3", kind: "return", item_id: "i", qty: 1 },
  ];
  const { parts } = jobParts(moves);
  assert.equal(parts.length, 1);
  assert.equal(parts[0].allocated, 2);
  assert.equal(parts[0].used, 1);
  assert.equal(parts[0].returned, 1);
  assert.equal(parts[0].holding, 0);
});
