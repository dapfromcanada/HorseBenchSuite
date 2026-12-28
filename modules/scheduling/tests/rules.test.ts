// scheduling's screen checks and words (modules/scheduling/ui/rules.ts).
// Run: node --test modules/scheduling/tests/rules.test.ts   (Node 24 runs .ts as is)
//
// Also checks that every message the screens know is written word for word in the database's
// migration, so the screens and the database can never say different things.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import {
  addDays,
  checkRecallReason,
  checkSchedule,
  dateWords,
  dayHeading,
  emptyWeekWords,
  everyoneLabel,
  filterRows,
  groupByDay,
  isDatabaseMessage,
  MESSAGES,
  minutesToWords,
  outSentence,
  personLabel,
  problemList,
  problemSentence,
  seesWholeSchedule,
  readHoursMinutes,
  recallQuestion,
  STATUS_BADGE,
  timeWords,
} from "../ui/rules.ts";

const MIGRATION = ["20261207400000_scheduling_phase1.sql", "20261209400000_scheduling_recall.sql", "20261217120000_scheduling_person_check.sql", "20261219220000_scheduling_schedule_permission.sql"]
  .map((f) => readFileSync(new URL(`../db/migrations/${f}`, import.meta.url), "utf8"))
  .join("\n");
const sql = (m: string) => m.replaceAll("'", "''");

test("every message is the migration's, word for word", () => {
  for (const m of Object.values(MESSAGES)) {
    assert.ok(MIGRATION.includes(sql(m)), `not in the migration: ${m}`);
  }
});

test("the database's messages are recognised; anything else is not", () => {
  assert.ok(isDatabaseMessage("Choose today or a later day."));
  assert.ok(isDatabaseMessage("Jordan Price can't do this job on Dec 7, 2026: missing Hydraulics repair and Lockout/tagout."));
  assert.ok(isDatabaseMessage("Tom Kowalczyk can't do this job on Dec 15, 2026: Lockout/tagout expired on Dec 12, 2026."));
  assert.ok(isDatabaseMessage("Otto Other can't be scheduled: not an active member of this business."));
  assert.ok(isDatabaseMessage("This person can't be scheduled."));
  assert.ok(
    isDatabaseMessage(
      "Choose today or a later day. The expected time can't be less than 0. Jordan Price can't do this job on Dec 4, 2026: missing Manual machining.",
    ),
  );
  assert.ok(!isDatabaseMessage("duplicate key value violates unique constraint \"assignments_one_per_job\""));
  assert.ok(!isDatabaseMessage("Choose today or a later day. something else"));
  assert.ok(!isDatabaseMessage(""));
});

test("dates are shown as Dec 7, 2026, never shifted", () => {
  assert.equal(dateWords("2026-12-07"), "Dec 7, 2026");
  assert.equal(dateWords("2027-01-04"), "Jan 4, 2027");
  assert.equal(dateWords(null), "");
  assert.equal(dayHeading("2026-12-07"), "Mon, Dec 7, 2026");
  assert.equal(addDays("2026-12-30", 3), "2027-01-02");
  assert.equal(addDays("2026-03-01", -1), "2026-02-28");
});

test("times and minutes in words", () => {
  assert.equal(timeWords("08:30:00"), "8:30 AM");
  assert.equal(timeWords("12:05"), "12:05 PM");
  assert.equal(timeWords("00:00"), "12:00 AM");
  assert.equal(timeWords(null), "");
  assert.equal(minutesToWords(210), "3 h 30 min");
  assert.equal(minutesToWords(60), "1 h");
  assert.equal(minutesToWords(45), "45 min");
  assert.equal(minutesToWords(0), "0 min");
  assert.equal(minutesToWords(null), "");
  assert.deepEqual(readHoursMinutes("", ""), { minutes: null, problem: null });
  assert.deepEqual(readHoursMinutes("3", "30"), { minutes: 210, problem: null });
  assert.deepEqual(readHoursMinutes("", "45"), { minutes: 45, problem: null });
  assert.equal(readHoursMinutes("-1", "").problem, "Use whole numbers of hours and minutes.");
  assert.equal(readHoursMinutes("1", "60").problem, "Minutes must be 0 to 59.");
});

test("the Schedule form's checks, against the shop's date", () => {
  const ok = { userId: "u", workOn: "2026-12-07", startTime: "", hours: "", minutes: "" };
  assert.deepEqual(problemList(checkSchedule(ok, "2026-12-07")), []);
  assert.deepEqual(problemList(checkSchedule({ ...ok, workOn: "2026-12-06" }, "2026-12-07")), ["Choose today or a later day."]);
  assert.deepEqual(problemList(checkSchedule({ ...ok, workOn: "" }, "2026-12-07")), ["Choose a day."]);
  assert.deepEqual(problemList(checkSchedule({ ...ok, userId: "", minutes: "75" }, "2026-12-07")), ["Choose a person.", "Minutes must be 0 to 59."]);
});

test("the Schedule list: grouped by day, then time, then number; filters", () => {
  const rows = [
    { job_number: 3, work_on: "2026-12-08", start_time: null, user_id: "a", problems: [] },
    { job_number: 2, work_on: "2026-12-07", start_time: "13:00:00", user_id: "b", problems: ["missing Welding"] },
    { job_number: 1, work_on: "2026-12-07", start_time: "08:00:00", user_id: "a", problems: [] },
    { job_number: 4, work_on: "2026-12-07", start_time: null, user_id: "a", problems: [] },
  ];
  const g = groupByDay(rows);
  assert.deepEqual(g.map((d) => d.day), ["2026-12-07", "2026-12-08"]);
  assert.deepEqual(g[0]?.rows.map((r) => r.job_number), [1, 2, 4]);
  assert.deepEqual(filterRows(rows, { userId: "a", from: "", to: "", problemsOnly: false }).map((r) => r.job_number), [3, 1, 4]);
  assert.deepEqual(filterRows(rows, { userId: "", from: "2026-12-08", to: "2026-12-14", problemsOnly: false }).map((r) => r.job_number), [3]);
  assert.deepEqual(filterRows(rows, { userId: "", from: "", to: "", problemsOnly: true }).map((r) => r.job_number), [2]);
  assert.equal(problemSentence("missing Welding"), "Missing Welding.");
  assert.equal(problemSentence("Lockout/tagout expired on Dec 12, 2026"), "Lockout/tagout expired on Dec 12, 2026.");
});

test("recall (Phase 2): the SPEC's words, the reason check, the Out badge", () => {
  assert.equal(recallQuestion(1361, "Tom Kowalczyk"), "Recall job 1361 from Tom Kowalczyk's tablet?");
  assert.equal(outSentence("Tom Kowalczyk"), "This job is out on Tom Kowalczyk's tablet. Recall it first.");
  // The database builds the same sentence with format('This job is out on %s''s tablet. Recall it first.').
  assert.ok(MIGRATION.includes("This job is out on %s''s tablet. Recall it first."));
  assert.ok(isDatabaseMessage(outSentence("Tom Kowalczyk")));
  assert.ok(isDatabaseMessage("This job isn't out on a tablet."));
  assert.ok(isDatabaseMessage("Say why you're recalling it."));
  assert.deepEqual(checkRecallReason("   "), { reason: "", problem: "Say why you're recalling it." });
  assert.deepEqual(checkRecallReason("  Customer moved the visit  "), { reason: "Customer moved the visit", problem: null });
  assert.deepEqual(STATUS_BADGE.checked_out, { tone: "todo", label: "Out" });
  assert.notEqual(STATUS_BADGE.checked_out?.tone, "danger");
});

test("an agent's refusal (outside audit C2) is one of the database's messages", () => {
  assert.equal(MESSAGES.agent, "A person has to do this.");
  assert.ok(isDatabaseMessage("A person has to do this."));
});

test("slice 5.1: an office person switched off for 'schedule' gets the database's own sentence", () => {
  assert.equal(MESSAGES.switchedOff, "You can't change the schedule. Ask an admin to turn it on for you.");
  assert.ok(isDatabaseMessage(MESSAGES.switchedOff));
  assert.equal(MESSAGES.changers, "Only an admin or office staff can change the schedule.");
});

test("the Person list says who can't, and why only when the database gives the reason (D5)", () => {
  const tom = { person_name: "Tom Kowalczyk", can_do: true, reason: null };
  const why = { person_name: "Jordan Price", can_do: false, reason: "missing Welding" };
  const hidden = { ...why, reason: null };
  assert.equal(personLabel(tom), "Tom Kowalczyk");
  assert.equal(personLabel(why), "Jordan Price: can't (missing Welding)");
  assert.equal(personLabel(hidden), "Jordan Price: can't do this job");
  assert.equal(everyoneLabel([tom, why]), "Show everyone, with the reason they can't");
  assert.equal(everyoneLabel([tom, hidden]), "Show everyone");
  assert.equal(everyoneLabel([]), "Show everyone, with the reason they can't");
});

test("explore #3: the office sees the whole schedule, switch on or off; a tech only if they may change it", () => {
  const who: [string | null, boolean][] = [["owner", true], ["office", true], ["office", false], ["tech", true], ["tech", false], [null, false]];
  assert.deepEqual(who.map(([role, can]) => seesWholeSchedule(role, can)), [true, true, true, true, false, false]);
});

test("explore #3: an empty week tells only someone who can schedule how to", () => {
  assert.equal(emptyWeekWords(true, true), "Nothing scheduled this week. Open a job and choose Schedule.");
  assert.equal(emptyWeekWords(true, false), "Nothing scheduled this week.");
  assert.equal(emptyWeekWords(false, false), "Nothing on your schedule this week.");
});
