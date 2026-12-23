// Slice 5.9 (Derek approved 2026-12-23): a tech sees other people's names, from
// foundation_person_name_v1 (names only, own shop only). modules/jobs/ui/rules.ts readableAssignment.
// Run: node --test modules/jobs/tests/names.test.ts   (Node 24 runs .ts as is)
// pass3.test.ts keeps the fallback: no names at all still says "Someone else".

import assert from "node:assert/strict";
import { test } from "node:test";
import { OTHER_PERSON, readableAssignment } from "../ui/rules.ts";

const AARON = "d1000000-0000-4000-8000-000000000006";
const base = { job_id: "j", user_id: AARON, work_on: "2026-12-21", start_time: null };
const names = new Map([
  [AARON, "Aaron Little"],
  ["d1000000-0000-4000-8000-000000000005", "Tom Kowalczyk"],
]);

test("a person the reader can't read, in the names view: their name, and still no problem", () => {
  const a = readableAssignment({ ...base, person_name: null, problems: ["not an active member of this business"] }, names);
  assert.equal(a.person_name, "Aaron Little");
  assert.deepEqual(a.problems, []);
  assert.equal(a.personHidden, true);
});

test("a person not in the names view: the fallback word, never null", () => {
  const a = readableAssignment({ ...base, user_id: "d2000000-0000-4000-8000-000000000001", person_name: null, problems: null }, names);
  assert.equal(a.person_name, OTHER_PERSON);
  assert.equal(a.person_name, "Someone else");
  assert.deepEqual(a.problems, []);
});

test("a person the reader can read: the name from scheduling's view wins, real problems kept", () => {
  const real = ["Lockout/tagout expired on Dec 12, 2026"];
  const a = readableAssignment({ ...base, person_name: "Aaron Little", problems: real }, new Map([[AARON, "Someone Wrong"]]));
  assert.equal(a.person_name, "Aaron Little");
  assert.deepEqual(a.problems, real);
  assert.equal(a.personHidden, false);
});

test("an empty names map (the view can't be read): the fallback word", () => {
  assert.equal(readableAssignment({ ...base, person_name: null, problems: [] }, new Map()).person_name, "Someone else");
});
