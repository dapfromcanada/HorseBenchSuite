// jobs' screen checks and words (modules/jobs/ui/rules.ts).
// Run: node --test modules/jobs/tests/rules.test.ts   (Node 24 runs .ts as is)
//
// Also checks that every message the screens know is written word for word in the database's
// migration, so the screens and the database can never say different things.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import {
  checkJob,
  checkMarkDone,
  checkJobTypeName,
  checkNextNumber,
  EMPTY_JOB,
  finalWords,
  isDatabaseMessage,
  jobRow,
  matchesSearch,
  MESSAGES,
  minutesToWords,
  problemList,
  readHoursMinutes,
  splitMinutes,
  statusBadge,
  TIME_WORDS,
  todayIn,
} from "../ui/rules.ts";

const MIGRATION =
  readFileSync(new URL("../db/migrations/20261207300000_jobs_phase1.sql", import.meta.url), "utf8") +
  readFileSync(new URL("../db/migrations/20261207300200_jobs_slice_h.sql", import.meta.url), "utf8");
const CUSTOMERS = readFileSync(new URL("../../customers/db/migrations/20261207200000_customers_sites_equipment.sql", import.meta.url), "utf8");

/** A message as it is written inside a SQL string ('' for '). */
const sql = (m: string) => m.replace(/'/g, "''");

test("every jobs message is the database's own words", () => {
  const ours = Object.entries(MESSAGES).filter(([k]) => !["siteNotCustomers", "machineNotAtSite", "scheduleChangers"].includes(k));
  for (const [key, m] of ours) {
    assert.ok(MIGRATION.includes(sql(m)), `${key}: "${m}" is in the migration`);
  }
  assert.ok(CUSTOMERS.includes(sql(MESSAGES.siteNotCustomers)), "customers' site message");
  assert.ok(CUSTOMERS.includes(sql(MESSAGES.machineNotAtSite)), "customers' machine message");
});

test("the database's messages are recognised; anything else is not shown as is", () => {
  for (const m of Object.values(MESSAGES)) assert.ok(isDatabaseMessage(m), m);
  assert.ok(isDatabaseMessage("There's already a job type called Inspection."));
  assert.ok(isDatabaseMessage("This job type already needs Forklift."));
  assert.ok(isDatabaseMessage("Job numbers already go up to 1360. Choose a number above 1360."));
  assert.ok(isDatabaseMessage("Hydraulic pump rebuild is archived. Bring it back first."));
  assert.ok(!isDatabaseMessage('duplicate key value violates unique constraint "jobs_number_key"'));
  assert.ok(!isDatabaseMessage("permission denied for table jobs"));
});

test("the job form: customer, site, job type and description are needed, in that order", () => {
  assert.deepEqual(problemList(checkJob(EMPTY_JOB)), [MESSAGES.customer, MESSAGES.site, MESSAGES.jobType, MESSAGES.description]);
  const ok = { ...EMPTY_JOB, customerId: "c", siteId: "s", jobTypeId: "t", description: "Fix it" };
  assert.deepEqual(problemList(checkJob(ok)), []);
  assert.deepEqual(problemList(checkJob({ ...ok, description: "   " })), [MESSAGES.description]);
  assert.deepEqual(jobRow({ ...ok, description: "  Fix it  " }), {
    customer_id: "c",
    site_id: "s",
    equipment_id: null,
    job_type_id: "t",
    description: "Fix it",
    due_on: null,
  });
});

test("time worked and usual time: hours and minutes", () => {
  assert.equal(minutesToWords(210), "3 h 30 min");
  assert.equal(minutesToWords(60), "1 h");
  assert.equal(minutesToWords(45), "45 min");
  assert.equal(minutesToWords(0), "0 min");
  assert.equal(minutesToWords(null), "");
  assert.deepEqual(splitMinutes(210), { hours: "3", minutes: "30" });
  assert.deepEqual(readHoursMinutes("3", "30"), { minutes: 210, problem: null });
  assert.deepEqual(readHoursMinutes("", "45"), { minutes: 45, problem: null });
  assert.deepEqual(readHoursMinutes("", ""), { minutes: null, problem: null });
  assert.deepEqual(readHoursMinutes("-1", ""), { minutes: null, problem: TIME_WORDS.wholeNumber });
  assert.deepEqual(readHoursMinutes("1.5", ""), { minutes: null, problem: TIME_WORDS.wholeNumber });
  assert.deepEqual(readHoursMinutes("1", "75"), { minutes: null, problem: TIME_WORDS.minutesUnder60 });
});

test("statuses: badge and words; done and cancelled are final", () => {
  assert.deepEqual(statusBadge("done"), { tone: "done", label: "Done" });
  assert.deepEqual(statusBadge("open"), { tone: "todo", label: "Open" });
  assert.deepEqual(statusBadge("cancelled"), { tone: "neutral", label: "Cancelled" });
  assert.equal(finalWords("done"), MESSAGES.done);
  assert.equal(finalWords("cancelled"), MESSAGES.cancelled);
  assert.equal(finalWords("open"), null);
  assert.equal(finalWords("scheduled"), null);
});

test("jobs list search: number, customer or machine, every word", () => {
  const row = { number: 1361, customer: "Paris Plains Dairy", machine: "Milk pump #2", serial: "MP-2200" };
  assert.ok(matchesSearch(row, "1361"));
  assert.ok(matchesSearch(row, "paris pump"));
  assert.ok(matchesSearch(row, "mp-2200"));
  assert.ok(matchesSearch(row, "  "));
  assert.ok(!matchesSearch(row, "brant"));
});

test("job type names and the first job number", () => {
  const others = [{ name: "Inspection" }, { name: "Cambridge Co." }];
  assert.equal(checkJobTypeName("  ", others), MESSAGES.name);
  assert.equal(checkJobTypeName("inspection", others), "There's already a job type called Inspection.");
  assert.equal(checkJobTypeName("cambridge co.", others), "There's already a job type called Cambridge Co.");
  assert.equal(checkJobTypeName("Weld repair", others), null);
  assert.equal(checkNextNumber("0", null), MESSAGES.numberTooLow);
  assert.equal(checkNextNumber("abc", null), MESSAGES.numberTooLow);
  assert.equal(checkNextNumber("1", null), null);
  assert.equal(checkNextNumber("1360", 1360), "Job numbers already go up to 1360. Choose a number above 1360.");
  assert.equal(checkNextNumber("1361", 1360), null);
});

// ---------------------------------------------------------------- slice (h): mark done

test("the shop's date comes from its own time zone, not the computer's or UTC", () => {
  // 9:30 PM in Toronto on Dec 5 is already Dec 6 in UTC (finding #54).
  const evening = new Date("2026-12-06T02:30:00Z");
  assert.equal(todayIn("America/Toronto", evening), "2026-12-05");
  assert.equal(todayIn("UTC", evening), "2026-12-06");
  assert.equal(todayIn("Pacific/Kiritimati", evening), "2026-12-06");
  assert.equal(todayIn("Pacific/Pago_Pago", new Date("2026-12-06T10:30:00Z")), "2026-12-05");
});

test("Mark done: date given and not in the future, time worked given, every problem in order", () => {
  const today = "2026-12-05";
  assert.deepEqual(checkMarkDone({ doneOn: today, hours: "2", minutes: "30" }, today), { doneOn: null, time: null, minutes: 150 });
  assert.deepEqual(checkMarkDone({ doneOn: "2026-12-04", hours: "0", minutes: "45" }, today).doneOn, null);
  assert.equal(checkMarkDone({ doneOn: "", hours: "1", minutes: "" }, today).doneOn, MESSAGES.doneDate);
  assert.equal(checkMarkDone({ doneOn: "2026-12-06", hours: "1", minutes: "" }, today).doneOn, MESSAGES.futureDone);
  assert.equal(checkMarkDone({ doneOn: today, hours: "", minutes: "" }, today).time, MESSAGES.timeWorked);
  assert.equal(checkMarkDone({ doneOn: today, hours: "1", minutes: "75" }, today).time, TIME_WORDS.minutesUnder60);
  assert.equal(checkMarkDone({ doneOn: today, hours: "0", minutes: "0" }, today).time, null, "0 minutes is a time (as the database)");
});

test("Mark done's refusals from the database are shown as they are", () => {
  for (const m of [
    MESSAGES.scheduleFirst,
    MESSAGES.whoMarksDone,
    MESSAGES.futureDone,
    "Tom Kowalczyk's Lockout/tagout expired on Dec 12, 2026. This job can't be marked done for that day.",
    "Tom Kowalczyk's Hydraulics repair expired on Dec 5, 2026 and Lockout/tagout expired on Dec 5, 2026. This job can't be marked done for that day.",
    "Otto Other isn't an active member of this business. This job can't be marked done for that day.",
    MESSAGES.scheduleChangers,
  ]) {
    assert.ok(isDatabaseMessage(m), m);
  }
  assert.ok(!isDatabaseMessage("permission denied for function jobs_mark_done"));
});
