// Slice 5.9: the Schedule loads one week at a time. When "Week from" changes while an earlier
// load is still running, the earlier answer can arrive last; it must be dropped, not shown.
// (Found in the full run: the week was set during the first load, and today's empty week won.)
// Run: node --test modules/scheduling/tests/newest_load.test.ts   (Node 24 runs .ts as is)

import assert from "node:assert/strict";
import { test } from "node:test";
import { newestOnly } from "../ui/rules.ts";

function later<T>(value: T, ms: number) {
  return new Promise<T>((done) => setTimeout(() => done(value), ms));
}

test("an older load that answers last is dropped", async () => {
  const start = newestOnly();
  const shown: string[] = [];
  const load = async (week: string, ms: number) => {
    const isNewest = start();
    const rows = await later(week, ms);
    if (isNewest()) shown.push(rows);
  };
  await Promise.all([load("this week", 40), load("2027-01-01 week", 5)]);
  assert.deepEqual(shown, ["2027-01-01 week"]);
});

test("one load on its own is shown", async () => {
  const start = newestOnly();
  const isNewest = start();
  await later(null, 1);
  assert.equal(isNewest(), true);
});
