// Click-through pass 3 (2026-12-19), jobs' two items (modules/jobs/ui/rules.ts).
// Run: node --test modules/jobs/tests/pass3.test.ts   (Node 24 runs .ts as is)
//
// 1. A tech can't read other people's person rows (own only, Derek 2026-12-12, audit C3), so
//    scheduling's view gives no name and a "not an active member" problem for them. The screens
//    show a plain word for the name and never count a person they can't read as a problem; a real
//    problem on a person they can read still shows.
// 2. A recalled job's work, once sent, says "Your work on job N was sent. The office will review
//    it." (overseer approved); other answers keep their words.

import assert from "node:assert/strict";
import { test } from "node:test";
import { checkInAnswerWords, OTHER_PERSON, readableAssignment } from "../ui/rules.ts";

const base = { job_id: "j", user_id: "u", work_on: "2026-12-21", start_time: null };

test("a person the reader can't read: a plain word, never null, and no problem", () => {
  const a = readableAssignment({ ...base, person_name: null, problems: ["not an active member of this business"] });
  assert.equal(OTHER_PERSON, "Someone else");
  assert.equal(a.person_name, "Someone else");
  assert.deepEqual(a.problems, []);
  assert.equal(a.personHidden, true);
});

test("a person the reader can read: name and real problems kept", () => {
  const real = ["Lockout/tagout expired on Dec 12, 2026"];
  const a = readableAssignment({ ...base, person_name: "Tom Kowalczyk", problems: real });
  assert.equal(a.person_name, "Tom Kowalczyk");
  assert.deepEqual(a.problems, real);
  assert.equal(a.personHidden, false);
  assert.deepEqual(readableAssignment({ ...base, person_name: "Tom Kowalczyk", problems: null }).problems, null);
});

test("a recalled job's work, once sent: 'Your work on job N was sent.'", () => {
  assert.equal(
    checkInAnswerWords(1354, "needs_review", ["This job was recalled on Dec 18, 2026 before this work arrived."]),
    "Your work on job 1354 was sent. The office will review it.",
  );
});

test("other answers keep their words", () => {
  assert.equal(checkInAnswerWords(1354, "applied", []), "Job 1354 was checked in.");
  assert.equal(checkInAnswerWords(1354, "needs_review", ["Tom Kowalczyk's Lockout/tagout expired on Dec 12, 2026."]),
    "Job 1354 was checked in. The office will review it.");
});
