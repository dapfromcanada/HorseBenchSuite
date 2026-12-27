// Phase 5 exploratory pass (2026-12-27), jobs' four items (modules/jobs/ui/rules.ts).
// Run: node --test modules/jobs/tests/explore_p5.test.ts   (Node 24 runs .ts as is)
//
// #2  Priya with "Make invoices" off: the Job page shows no Invoice fact (it was empty).
// #10 The tablet names the work order: "Finish work order 1 of job 1347?", "Work order 1 is
//     checked in. 2 more on this job.", Parts "3 on this work order".
// #12 Times one way: "9:00 AM" (the Work orders tab wrote "09:00").
// #13 Hours -2: "Hours and minutes must be 0 or more." (not "Use whole numbers ...").
// Words approved by the overseer, 2026-12-27.

import assert from "node:assert/strict";
import { test } from "node:test";
import {
  checkInAnswerWords,
  checkedInWords,
  clockWords,
  finishTitle,
  onJobWords,
  partsNoneWords,
  readHoursMinutes,
  showInvoiceFact,
} from "../ui/rules.ts";

test("#2: the Invoice fact shows only to an office person who may make invoices, with money on", () => {
  assert.equal(showInvoiceFact({ isOffice: true, moneyOn: true, canBill: true }), true);
  assert.equal(showInvoiceFact({ isOffice: true, moneyOn: true, canBill: false }), false);
  assert.equal(showInvoiceFact({ isOffice: true, moneyOn: false, canBill: true }), false);
  assert.equal(showInvoiceFact({ isOffice: false, moneyOn: true, canBill: true }), false);
});

test("#10: finishing a work order names it; work orders off keeps the job's words", () => {
  assert.equal(finishTitle(1347, 1), "Finish work order 1 of job 1347?");
  assert.equal(finishTitle(1361, 4), "Finish work order 4 of job 1361?");
  assert.equal(finishTitle(1354, null), "Finish job 1354?");
});

test("#10: after check-in the tablet says which work order and how many are left", () => {
  assert.equal(checkedInWords(1347, "applied", { number: 1, more: 2, several: true }), "Work order 1 is checked in. 2 more on this job.");
  assert.equal(checkedInWords(1347, "applied", { number: 2, more: 1, several: true }), "Work order 2 is checked in. 1 more on this job.");
  assert.equal(checkedInWords(1347, "applied", { number: 3, more: 0, several: true }), "Work order 3 is checked in.");
  assert.equal(
    checkedInWords(1347, "needs_review", { number: 1, more: 2, several: true }),
    "Work order 1 is checked in. 2 more on this job. The office will review it.",
  );
  // One work order on the job: the job's words, as before.
  assert.equal(checkedInWords(1354, "applied", { number: 1, more: 0, several: false }), "Job 1354 was checked in.");
  // Not known (yet, or no signal): words that are true either way, never "Job N was checked in."
  assert.equal(checkedInWords(1347, "applied", "unknown"), "Your work on job 1347 was checked in.");
  assert.equal(checkedInWords(1347, "needs_review", "unknown"), "Your work on job 1347 was checked in. The office will review it.");
  // No work order asked for (the E14 words): as before.
  assert.equal(checkedInWords(1354, "applied"), "Job 1354 was checked in.");
  assert.equal(checkInAnswerWords(1347, "applied", [], { number: 1, more: 2, several: true }), "Work order 1 is checked in. 2 more on this job.");
});

test("#10: the tablet's Parts tab on a work order says 'on this work order'", () => {
  assert.equal(onJobWords(3, "each", true), "3 on this work order");
  assert.equal(onJobWords(4, "L", true), "4 L on this work order");
  assert.equal(onJobWords(4, "L"), "4 L on this job");
  assert.equal(partsNoneWords(true), "No parts on this work order.");
  assert.equal(partsNoneWords(false), "No parts on this job.");
});

test("#12: a start time is written one way, '9:00 AM'", () => {
  assert.equal(clockWords("09:00:00"), "9:00 AM");
  assert.equal(clockWords("09:00"), "9:00 AM");
  assert.equal(clockWords("12:00:00"), "12:00 PM");
  assert.equal(clockWords("13:05:00"), "1:05 PM");
  assert.equal(clockWords("00:30:00"), "12:30 AM");
});

test("#13: a negative number of hours or minutes says 0 or more", () => {
  assert.deepEqual(readHoursMinutes("-2", ""), { minutes: null, problem: "Hours and minutes must be 0 or more." });
  assert.deepEqual(readHoursMinutes("1", "-5"), { minutes: null, problem: "Hours and minutes must be 0 or more." });
  // Not a whole number: as before.
  assert.deepEqual(readHoursMinutes("1.5", ""), { minutes: null, problem: "Use whole numbers of hours and minutes." });
  assert.deepEqual(readHoursMinutes("2", "30"), { minutes: 150, problem: null });
});
