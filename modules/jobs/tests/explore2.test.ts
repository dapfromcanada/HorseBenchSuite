// Second exploratory pass (main e7d6189, 2026-12-31), jobs' screen half (modules/jobs/ui/rules.ts).
// Run: node --test modules/jobs/tests/explore2.test.ts   (Node 24 runs .ts as is)
//
// #5  A permit's name: at most 60 characters, "Keep the permit name to 60 characters or fewer."
// #6  Certifications apply to our own crew only: Outside and Client work orders show no tick boxes
//     and save none.
// #10 A due date before today warns, never blocks: "That due date is in the past." (form, and the
//     job's warning while the job isn't done).
// #13 Offline, My jobs shows the scheduled jobs it already knows, with "You're offline. Connect to
//     take a job out."; knowing none, "You're offline. Connect to see your jobs."
// #15 After Save permit the job page opens on the Permits tab.
// Words approved by the overseer (Derek's 2026-12-31 go-ahead).

import assert from "node:assert/strict";
import { test } from "node:test";
import {
  certsApply,
  certsToSave,
  dueDateWarning,
  isDatabaseMessage,
  jobDueWarnings,
  knownSchedule,
  offlineMyJobsWords,
  permitKindProblem,
  PLAN_WORDS,
  tabFrom,
} from "../ui/rules.ts";
import { paths } from "../ui/paths.ts";

test("#5: a permit name of 60 characters is fine; 61 is refused with the approved words", () => {
  assert.equal(PLAN_WORDS.permitKindLong, "Keep the permit name to 60 characters or fewer.");
  assert.equal(permitKindProblem("B".repeat(60)), null);
  assert.equal(permitKindProblem("  " + "B".repeat(60) + "  "), null);
  assert.equal(permitKindProblem("B".repeat(61)), "Keep the permit name to 60 characters or fewer.");
  assert.equal(permitKindProblem("   "), "Add what kind of permit this is.");
  assert.equal(permitKindProblem("Building permit"), null);
  // The database's refusal shows as it is sent.
  assert.equal(isDatabaseMessage("Keep the permit name to 60 characters or fewer."), true);
});

test("#6: certifications are for our own work orders only", () => {
  assert.equal(certsApply("ours"), true);
  assert.equal(certsApply("outside"), false);
  assert.equal(certsApply("client"), false);
  assert.deepEqual(certsToSave("ours", ["a", "b"]), ["a", "b"]);
  assert.deepEqual(certsToSave("outside", ["a", "b"]), []);
  assert.deepEqual(certsToSave("client", ["a"]), []);
});

test("#10: a due date before today warns on the form; today and later don't", () => {
  assert.equal(dueDateWarning("2020-01-01", "2026-12-31"), "That due date is in the past.");
  assert.equal(dueDateWarning("2026-12-30", "2026-12-31"), "That due date is in the past.");
  assert.equal(dueDateWarning("2026-12-31", "2026-12-31"), null);
  assert.equal(dueDateWarning("2027-01-04", "2026-12-31"), null);
  assert.equal(dueDateWarning("", "2026-12-31"), null);
  assert.equal(dueDateWarning(null, "2026-12-31"), null);
});

test("#10: the job warns about a past due date while it isn't done", () => {
  assert.deepEqual(jobDueWarnings("2020-01-01", "2026-12-31", "open"), ["Warning: That due date is in the past."]);
  assert.deepEqual(jobDueWarnings("2020-01-01", "2026-12-31", "scheduled"), ["Warning: That due date is in the past."]);
  assert.deepEqual(jobDueWarnings("2020-01-01", "2026-12-31", "checked_out"), ["Warning: That due date is in the past."]);
  assert.deepEqual(jobDueWarnings("2020-01-01", "2026-12-31", "done"), []);
  assert.deepEqual(jobDueWarnings("2020-01-01", "2026-12-31", "cancelled"), []);
  assert.deepEqual(jobDueWarnings("2027-01-04", "2026-12-31", "open"), []);
  assert.deepEqual(jobDueWarnings(null, "2026-12-31", "open"), []);
});

test("#13: offline, My jobs says why it can't take a job out", () => {
  assert.equal(offlineMyJobsWords(1), "You're offline. Connect to take a job out.");
  assert.equal(offlineMyJobsWords(3), "You're offline. Connect to take a job out.");
  assert.equal(offlineMyJobsWords(0), "You're offline. Connect to see your jobs.");
});

test("#13: the scheduled jobs it knows are the ones saved for this person only", () => {
  const saved = JSON.stringify({
    userId: "tom",
    scheduled: [{ job_id: "j1", job_number: 1354, work_on: "2027-01-06", job_type_name: null, customer: "Brant Valley Pumps" }],
    work: null,
  });
  assert.deepEqual(knownSchedule(saved, "tom"), {
    scheduled: [{ job_id: "j1", job_number: 1354, work_on: "2027-01-06", job_type_name: null, customer: "Brant Valley Pumps" }],
    work: null,
  });
  // Someone else on this tablet sees nothing of Tom's.
  assert.equal(knownSchedule(saved, "mei"), null);
  assert.equal(knownSchedule(null, "tom"), null);
  assert.equal(knownSchedule("not json", "tom"), null);
  assert.equal(knownSchedule(JSON.stringify({ userId: "tom", scheduled: "x", work: null }), "tom"), null);
});

test("#15: after Save permit the job page opens on Permits", () => {
  assert.equal(paths.jobTab("j1", "permits"), "/m/jobs/job/j1?tab=permits");
  assert.equal(tabFrom("?tab=permits", ["details", "work-orders", "permits"]), "permits");
  // A tab the page doesn't have, or none: the first tab as before.
  assert.equal(tabFrom("?tab=permits", ["details"]), null);
  assert.equal(tabFrom("", ["details", "permits"]), null);
  assert.equal(tabFrom("?tab=", ["details", "permits"]), null);
});
