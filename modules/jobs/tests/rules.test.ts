// jobs' screen checks and words (modules/jobs/ui/rules.ts).
// Run: node --test modules/jobs/tests/rules.test.ts   (Node 24 runs .ts as is)
//
// Also checks that every message the screens know is written word for word in the database's
// migration, so the screens and the database can never say different things.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import {
  bannerWords,
  checkPartQty,
  checkedInWords,
  checkPhoto,
  DAY_MINUTES,
  dayLimitWords,
  overDay,
  pageOf,
  pageWords,
  LIST_WORDS,
  PHOTO_MAX_BYTES,
  PHOTO_WORDS,
  onJobWords,
  PART_WORDS,
  partRows,
  qtyWords,
  usedWords,
  wholeUnitsWords,
  checkAddNote,
  checkAddTime,
  checkFinish,
  checkJob,
  checkMarkDone,
  checkJobTypeName,
  checkNextNumber,
  EMPTY_JOB,
  FIELD_WORDS,
  finalWords,
  isDatabaseMessage,
  jobRow,
  matchesSearch,
  MESSAGES,
  minutesToWords,
  outWords,
  problemList,
  readHoursMinutes,
  recallTitle,
  recalledWords,
  splitMinutes,
  statusBadge,
  TIME_WORDS,
  todayIn,
} from "../ui/rules.ts";

const MIGRATION =
  readFileSync(new URL("../db/migrations/20261207300000_jobs_phase1.sql", import.meta.url), "utf8") +
  readFileSync(new URL("../db/migrations/20261207300200_jobs_slice_h.sql", import.meta.url), "utf8") +
  readFileSync(new URL("../db/migrations/20261209300000_jobs_phase2.sql", import.meta.url), "utf8") +
  readFileSync(new URL("../db/migrations/20261209300100_jobs_recall_reason.sql", import.meta.url), "utf8") +
  readFileSync(new URL("../db/migrations/20261213114500_jobs_person_check.sql", import.meta.url), "utf8");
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

test("Phase 2: the Out badge, the out and recall lines, and field work's refusals shown as they are", () => {
  assert.deepEqual(statusBadge("checked_out"), { tone: "todo", label: "Out" });
  assert.equal(finalWords("checked_out"), null);
  assert.equal(outWords("Tom Kowalczyk", "Dec 9, 2026"), "Out on Tom Kowalczyk's tablet since Dec 9, 2026");
  assert.equal(recallTitle(1361, "Tom Kowalczyk"), "Recall job 1361 from Tom Kowalczyk's tablet?");
  assert.equal(recalledWords("Customer moved the visit"), "Recalled by the office: Customer moved the visit");
  for (const m of [
    "This job is out on Tom Kowalczyk's tablet. Recall it first.",
    "This job is already out on Tom Kowalczyk's tablet.",
    "Tom Kowalczyk can't do this job on Dec 15, 2026: Lockout/tagout expired on Dec 12, 2026.",
    MESSAGES.noReview,
    MESSAGES.reviewedAlready,
    MESSAGES.recallWhy,
    MESSAGES.notOut,
  ]) {
    assert.ok(isDatabaseMessage(m), m);
  }
  // A screen rule, not the database's: never in MESSAGES, and word for word the SPEC's.
  assert.equal(FIELD_WORDS.useTablet, "Use a tablet to take a job out. On a phone, mark it done online.");
  assert.ok(!(Object.values(MESSAGES) as string[]).includes(FIELD_WORDS.useTablet));
});

test("the tablet: banner line, Add time, Add note and Finish job checks", () => {
  assert.equal(bannerWords({ online: false, syncing: false, unsynced: 1 }), "Offline · 1 job not synced");
  assert.equal(bannerWords({ online: false, syncing: false, unsynced: 2 }), "Offline · 2 jobs not synced");
  assert.equal(bannerWords({ online: false, syncing: false, unsynced: 0 }), "Offline · All synced");
  assert.equal(bannerWords({ online: true, syncing: false, unsynced: 0 }), "Online · All synced");
  assert.equal(bannerWords({ online: true, syncing: false, unsynced: 1 }), "Online · 1 job not synced");
  assert.equal(bannerWords({ online: true, syncing: true, unsynced: 1 }), "Online · Syncing…");
  assert.deepEqual(checkAddTime("3", "30"), { minutes: 210, problem: null });
  assert.deepEqual(checkAddTime("", ""), { minutes: null, problem: MESSAGES.minutesOver0 });
  assert.deepEqual(checkAddTime("0", "0"), { minutes: null, problem: MESSAGES.minutesOver0 });
  assert.deepEqual(checkAddTime("1", "75"), { minutes: null, problem: TIME_WORDS.minutesUnder60 });
  assert.equal(checkAddNote("   "), MESSAGES.noteEmpty);
  assert.equal(checkAddNote("Replaced the seal kit"), null);
  assert.equal(checkFinish("", "2026-12-09"), MESSAGES.doneDate);
  assert.equal(checkFinish("2026-12-10", "2026-12-09"), MESSAGES.futureDone);
  assert.equal(checkFinish("2026-12-09", "2026-12-09"), null);
});
test("the tablet's Parts tab: rows, the Used box and the words (Phase 3)", () => {
  const parts = {
    allocated: [
      { item_id: "oil", part_number: "HYD-OIL-46", name: "Hydraulic oil 46", unit: "L" as const, qty: 4 },
      { item_id: "sk", part_number: "SK-220", name: "Seal kit", unit: "each" as const, qty: 1 },
    ],
    list: [
      { item_id: "brg", part_number: "BRG-6204", name: "Bearing", unit: "each" as const, category: null, barcode: null },
      { item_id: "oil", part_number: "HYD-OIL-46", name: "Hydraulic oil 46", unit: "L" as const, category: null, barcode: null },
      { item_id: "sk", part_number: "SK-220", name: "Seal kit", unit: "each" as const, category: null, barcode: null },
    ],
  };
  // The parts on the job first (by number), then parts added from the list.
  assert.deepEqual(
    partRows(parts, [{ id: "l1", item_id: "brg", qty: 2 }, { id: "l2", item_id: "sk", qty: 1 }]).map((r) => [r.part_number, r.onJob, r.used]),
    [["HYD-OIL-46", 4, null], ["SK-220", 1, 1], ["BRG-6204", null, 2]],
  );
  // A used line for a part not in the list is still shown, by its id: nothing typed is hidden.
  assert.deepEqual(partRows({ allocated: [], list: [] }, [{ id: "l1", item_id: "x9", qty: 1 }]).map((r) => r.part_number), ["x9"]);
  // The Used box: blank removes; more than 0; whole units for "each" (inventory's sentences).
  assert.deepEqual(checkPartQty("", "each", "SK-220"), { qty: null, problem: null });
  assert.deepEqual(checkPartQty("1", "each", "SK-220"), { qty: 1, problem: null });
  assert.deepEqual(checkPartQty("4,5", "L", "HYD-OIL-46"), { qty: 4.5, problem: null });
  assert.deepEqual(checkPartQty("0", "L", "HYD-OIL-46"), { qty: null, problem: PART_WORDS.moreThan0 });
  assert.deepEqual(checkPartQty("-1", "each", "SK-220"), { qty: null, problem: PART_WORDS.moreThan0 });
  assert.deepEqual(checkPartQty("abc", "each", "SK-220"), { qty: null, problem: PART_WORDS.moreThan0 });
  assert.deepEqual(checkPartQty("1.5", "each", "SK-220"), { qty: null, problem: "SK-220 is counted in whole units." });
  assert.equal(wholeUnitsWords("SK-220"), "SK-220 is counted in whole units.");
  assert.equal(qtyWords(1, "each"), "1");
  assert.equal(qtyWords(4, "L"), "4 L");
  assert.equal(onJobWords(4, "L"), "4 L on this job");
  assert.equal(usedWords(1, "each"), "Used: 1");
  // inventory's sentences are shown as they come; they are inventory's database words.
  for (const m of [PART_WORDS.moreThan0, PART_WORDS.notThisBusiness, "SK-220 is counted in whole units."]) assert.ok(isDatabaseMessage(m), m);
  const inventory = readFileSync(new URL("../../inventory/db/migrations/20261209500000_inventory_phase3.sql", import.meta.url), "utf8");
  for (const m of [PART_WORDS.moreThan0, "is counted in whole units.", "That part isn''t in this business."]) assert.ok(inventory.includes(m), m);
});

test("E3: at most 24 hours per person per day, on the tablet and in the database's words", () => {
  assert.equal(DAY_MINUTES, 1440);
  const day = "2026-12-12";
  const entries = [
    { work_on: day, minutes: 600 },
    { work_on: day, minutes: 240 },
    { work_on: "2026-12-11", minutes: 1400 },
    { work_on: null, minutes: 900 },
  ];
  assert.equal(overDay(entries, day, 600), false, "exactly 24 h is fine");
  assert.equal(overDay(entries, day, 601), true, "24 h 1 min is over");
  assert.equal(overDay([], day, 99 * 60), true, "99 h in one go is over");
  assert.equal(overDay([], day, 1440), false);
  assert.equal(overDay(entries, "2026-12-11", 40), false, "another day counts on its own");
  assert.equal(overDay(entries, "2026-12-11", 41), true);
  const words = dayLimitWords("Tom Kowalczyk", "Dec 12, 2026");
  assert.equal(words, "Tom Kowalczyk would have more than 24 hours on Dec 12, 2026.");
  assert.ok(isDatabaseMessage(words), "the database's sentence is shown as it is");
  const sql = readFileSync(new URL("../db/migrations/20261212201500_jobs_day_limit.sql", import.meta.url), "utf8");
  assert.ok(sql.includes("'%s would have more than 24 hours on %s.'"), "the database says the same words");
  assert.ok(sql.includes("> 1440"), "the database's limit is the same");
});

test("E14: after check-in the tablet says the job was checked in", () => {
  assert.equal(checkedInWords(1354, "applied"), "Job 1354 was checked in.");
  assert.equal(checkedInWords(1354, "needs_review"), "Job 1354 was checked in. The office will review it.");
});

test("E17: the Jobs list shows 50 a page", () => {
  assert.deepEqual(pageOf(362, 0), { page: 0, pages: 8, from: 0, to: 50 });
  assert.deepEqual(pageOf(362, 7), { page: 7, pages: 8, from: 350, to: 362 });
  assert.deepEqual(pageOf(362, 9), { page: 7, pages: 8, from: 350, to: 362 }, "past the end: the last page");
  assert.deepEqual(pageOf(362, -1), { page: 0, pages: 8, from: 0, to: 50 });
  assert.deepEqual(pageOf(50, 0), { page: 0, pages: 1, from: 0, to: 50 }, "50 fit on one page");
  assert.deepEqual(pageOf(0, 0), { page: 0, pages: 1, from: 0, to: 0 });
  assert.equal(pageWords(pageOf(362, 0), 362), "Jobs 1–50 of 362");
  assert.equal(pageWords(pageOf(362, 7), 362), "Jobs 351–362 of 362");
  assert.equal(pageWords(pageOf(0, 0), 0), "Jobs 0–0 of 0");
});

test("a photo on the tablet: pictures only (JPEG, PNG, HEIC, WebP), up to 10 MB (audit C4)", () => {
  const MB = 1024 * 1024;
  assert.equal(PHOTO_WORDS.notAllowed, "Only photos can be added (JPEG, PNG, HEIC or WebP), up to 10 MB.");
  assert.equal(PHOTO_MAX_BYTES, 10 * MB);
  for (const type of ["image/jpeg", "image/png", "image/heic", "image/webp", "IMAGE/JPEG"]) {
    assert.equal(checkPhoto({ type, size: 2 * MB, name: "x" }), null, type);
  }
  assert.equal(checkPhoto({ type: "image/jpeg", size: 10 * MB }), null, "exactly 10 MB is fine");
  assert.equal(checkPhoto({ type: "image/jpeg", size: 10 * MB + 1 }), PHOTO_WORDS.notAllowed, "over 10 MB");
  assert.equal(checkPhoto({ type: "image/jpeg", size: 11 * MB }), PHOTO_WORDS.notAllowed, "11 MB");
  assert.equal(checkPhoto({ type: "image/jpeg", size: 0 }), PHOTO_WORDS.notAllowed, "an empty file");
  assert.equal(checkPhoto({ type: "application/x-msdownload", size: 100, name: "tool.exe" }), PHOTO_WORDS.notAllowed);
  assert.equal(checkPhoto({ type: "text/plain", size: 100, name: "notes.txt" }), PHOTO_WORDS.notAllowed);
  assert.equal(checkPhoto({ type: "image/gif", size: 100, name: "a.gif" }), PHOTO_WORDS.notAllowed);
  assert.equal(checkPhoto({ type: "application/x-msdownload", size: 100, name: "tool.jpg" }), PHOTO_WORDS.notAllowed,
    "a wrong type isn't saved by its ending");
  // No type (some devices give HEIC none): the ending counts.
  assert.equal(checkPhoto({ type: "", size: 100, name: "IMG_1.HEIC" }), null);
  assert.equal(checkPhoto({ type: "", size: 100, name: "tool.exe" }), PHOTO_WORDS.notAllowed);
  assert.equal(checkPhoto({ type: "", size: 100 }), PHOTO_WORDS.notAllowed);
  // The same limits as the bucket itself.
  const sql = readFileSync(new URL("../db/migrations/20261212171200_jobs_photo_limits.sql", import.meta.url), "utf8");
  assert.match(sql, /file_size_limit = 10485760/);
  assert.match(sql, /array\['image\/jpeg', 'image\/png', 'image\/heic', 'image\/webp'\]/);
  // The SPEC's words.
  const spec = readFileSync(new URL("../SPEC.md", import.meta.url), "utf8");
  assert.ok(spec.includes(PHOTO_WORDS.notAllowed), "the SPEC has the same sentence");
});
test("E5 (shell's request): the Jobs list's error page points to My jobs", () => {
  assert.equal(LIST_WORDS.myJobsOnError, "Jobs already on this tablet are in My jobs.");
});

test("C2: an agent's change is refused with the database's sentence, shown as it is", () => {
  assert.equal(MESSAGES.person, "A person has to do this.");
  assert.ok(isDatabaseMessage(MESSAGES.person));
  const sql = readFileSync(new URL("../db/migrations/20261213114500_jobs_person_check.sql", import.meta.url), "utf8");
  assert.ok(sql.includes("raise exception 'A person has to do this.' using errcode = '42501'"));
  assert.ok(sql.includes("public.foundation_caller_is_person()"), "asks foundation's one person check");
});