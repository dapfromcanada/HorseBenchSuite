// Audit D8 (2026-12-25): the Schedule sent the same week's read three times on first load. React
// runs every effect twice on the development server (StrictMode), and the "Week from" effect took
// its second run for a new week. onlyNew() answers true only when there is something new to load.
// Run: node --test modules/scheduling/tests/one_load.test.ts   (Node 24 runs .ts as is)

import assert from "node:assert/strict";
import { test } from "node:test";
import { onlyNew } from "../ui/rules.ts";

test("the same load asked for twice is one load", () => {
  const isNew = onlyNew<() => void>();
  const load = () => undefined;
  assert.deepEqual([isNew(load), isNew(load)], [true, false]);
});

test("another load is a new one, and so is going back to the first", () => {
  const isNew = onlyNew<string>();
  assert.deepEqual([isNew("a"), isNew("b"), isNew("a")], [true, true, true]);
});

test("the week on show at the start is never new, however often it is asked", () => {
  const isNewWeek = onlyNew("");
  assert.deepEqual([isNewWeek(""), isNewWeek("")], [false, false]);
  assert.deepEqual([isNewWeek("2027-01-04"), isNewWeek("2027-01-04"), isNewWeek("")], [true, false, true]);
});

test("first load of the Schedule, every effect run twice: one read", () => {
  // The screen's two effects, in the order React runs them on the development server.
  let reads = 0;
  const isNewLoad = onlyNew<string>();
  const isNewWeek = onlyNew("");
  const firstLoad = () => void (isNewLoad("load") && reads++);
  const weekChanged = (from: string) => void (isNewWeek(from) && reads++);
  firstLoad();
  weekChanged("");
  firstLoad();
  weekChanged("");
  assert.equal(reads, 1);
  weekChanged("2027-01-04");
  assert.equal(reads, 2);
});
