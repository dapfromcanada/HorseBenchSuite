// Suggest techs: the list's order is fixed, so tied suggestions never swap places
// (AUDIT_LOG P5-8; modules/ai/ui/suggestRules.ts orderSuggestions).
// Run: node --test modules/ai/tests/suggestOrder.test.ts   (Node 24 runs .ts as is)

import assert from "node:assert/strict";
import { test } from "node:test";
import { orderSuggestions } from "../ui/suggestRules.ts";

const tom = { id: "c3", work_on: "2026-12-28", start_time: "08:00:00", job_number: 1042, person_name: "Tom Fisher" };
const marcus = { id: "a1", work_on: "2026-12-28", start_time: "08:00:00", job_number: 1042, person_name: "Marcus Bell" };
const job1017 = { id: "b2", work_on: "2026-12-28", start_time: "08:00:00", job_number: 1017, person_name: "Tom Fisher" };
const earlier = { id: "d4", work_on: "2026-12-27", start_time: "13:00:00", job_number: 1099, person_name: "Aaron Kim" };
const twin1 = { id: "f6", work_on: "2026-12-29", start_time: "08:00:00", job_number: 1050, person_name: "Tom Fisher" };
const twin2 = { id: "e5", work_on: "2026-12-29", start_time: "08:00:00", job_number: 1050, person_name: "Tom Fisher" };

const rows = [tom, marcus, job1017, earlier, twin1, twin2];
const expected = ["d4", "b2", "a1", "c3", "e5", "f6"];

test("ties on day and start sort by job number, then person, then id", () => {
  assert.deepEqual(orderSuggestions(rows).map((r) => r.id), expected);
});

test("the same order whatever order the rows arrive in", () => {
  assert.deepEqual(orderSuggestions([...rows].reverse()).map((r) => r.id), expected);
  for (let i = 0; i < 50; i++) {
    const shuffled = [...rows].sort(() => Math.random() - 0.5);
    assert.deepEqual(orderSuggestions(shuffled).map((r) => r.id), expected);
  }
});

test("a missing start time or job number sorts first, and the input is left as it was", () => {
  const noStart = { id: "g7", work_on: "2026-12-28", start_time: null, job_number: null, person_name: null };
  const two = [tom, noStart];
  assert.deepEqual(orderSuggestions(two).map((r) => r.id), ["g7", "c3"]);
  assert.deepEqual(two.map((r) => r.id), ["c3", "g7"]);
});
