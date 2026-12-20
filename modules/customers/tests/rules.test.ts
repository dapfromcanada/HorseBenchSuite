// customers' screen checks and CSV reader (modules/customers/ui/rules.ts, csv.ts).
// Run: node --test modules/customers/tests/rules.test.ts   (Node 24 runs .ts as is)
//
// Also checks that the screen's words are word for word the database's and foundation's, so the
// screens, the database and Business details can never say different things about one value.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import {
  MESSAGES as FOUNDATION,
  PROVINCES as FOUNDATION_PROVINCES,
  tidyPostalCode as foundationTidy,
} from "../../foundation/ui/businessDetailsRules.ts";
import { COLUMNS, parseCsv, readImportFile, TEMPLATES } from "../ui/csv.ts";
import {
  addressLine,
  checkCustomer,
  checkEmail,
  checkPostal,
  checkProvince,
  checkSite,
  duplicateCustomer,
  EMPTY_CUSTOMER,
  EMPTY_SITE,
  isDatabaseMessage,
  MESSAGES,
  PROVINCES,
  siteRow,
  tidyPostalCode,
} from "../ui/rules.ts";

const migration = readFileSync(
  new URL("../db/migrations/20261207200000_customers_sites_equipment.sql", import.meta.url),
  "utf8",
);

test("province and postal code words, list and tidying are foundation's", () => {
  assert.equal(MESSAGES.provinceBad, FOUNDATION.provinceBad);
  assert.equal(MESSAGES.postalBad, FOUNDATION.postalBad);
  assert.deepEqual(PROVINCES, FOUNDATION_PROVINCES);
  for (const v of ["n3l0a1", "N3L 0A1", " n3l 0a1 ", "12345", "abc"]) assert.equal(tidyPostalCode(v), foundationTidy(v));
});

test("every message the screens show is the database's, word for word", () => {
  for (const m of Object.values(MESSAGES)) {
    assert.ok(migration.includes(m.replaceAll("'", "''")), `the migration says: ${m}`);
  }
});

test("names are needed", () => {
  assert.equal(checkCustomer({ ...EMPTY_CUSTOMER, name: "  " }).name, "Add a name.");
  assert.equal(checkSite({ ...EMPTY_SITE, name: "" }).name, "Add a name.");
  assert.equal(checkCustomer({ ...EMPTY_CUSTOMER, name: "Paris Plains Dairy" }).name, null);
});

test("email, province and postal code", () => {
  assert.equal(checkEmail("glen@"), "Email looks like name@example.com.");
  assert.equal(checkEmail("glen@brantvalleypumps.test"), null);
  assert.equal(checkEmail(""), null, "email is optional");
  assert.equal(checkProvince("NY"), "Province must be a Canadian province or territory.");
  assert.equal(checkProvince("on"), null);
  assert.equal(checkProvince(""), null, "province is optional");
  assert.equal(checkPostal("12345"), "Postal code looks like A1A 1A1.");
  assert.equal(checkPostal("D1A 1A1"), "Postal code looks like A1A 1A1.");
  assert.equal(checkPostal("n3l0a1"), null);
});

test("a site is saved tidied, blanks as empty", () => {
  assert.deepEqual(siteRow({ name: " Main barn ", street: "", city: "Paris", province: "on", postalCode: "n3l0a1", notes: " " }), {
    name: "Main barn",
    street: null,
    city: "Paris",
    province: "ON",
    postal_code: "N3L 0A1",
    notes: null,
  });
  assert.equal(addressLine({ street: "9 Mill St", city: "Fergus", province: "ON", postal_code: "N1M 0A1" }), "9 Mill St, Fergus, ON N1M 0A1");
});

test("duplicate and other database messages are recognised; anything else isn't", () => {
  assert.equal(duplicateCustomer("Paris Plains Dairy"), "There's already a customer called Paris Plains Dairy.");
  assert.equal(duplicateCustomer("Cambridge Conveyor Co."), "There's already a customer called Cambridge Conveyor Co.");
  assert.ok(isDatabaseMessage("There's already a customer called Paris Plains Dairy."));
  assert.ok(isDatabaseMessage("There's already a site called Main barn for this customer."));
  assert.ok(isDatabaseMessage("Paris Plains Dairy is archived. Bring it back first."));
  assert.ok(isDatabaseMessage("This has jobs, so it can't be deleted. Archive it instead."));
  assert.ok(!isDatabaseMessage('duplicate key value violates unique constraint "customers_active_name_key"'));
});

test("CSV: quotes, commas and line breaks inside quotes, blank lines keep their numbers", () => {
  const rows = parseCsv('﻿a,b\r\n"x, y","say ""hi"""\r\n\r\n"two\nlines",z\n');
  assert.deepEqual(rows, [
    { line: 1, values: ["a", "b"] },
    { line: 2, values: ["x, y", 'say "hi"'] },
    { line: 4, values: ["two\nlines", "z"] },
  ]);
});

test("both templates read back with no file problems", () => {
  for (const kind of ["customers", "equipment"] as const) {
    const r = readImportFile(kind, TEMPLATES[kind].text);
    assert.ok(r.ok, `${kind} template reads`);
    if (r.ok) {
      assert.equal(r.rows.length, 2);
      assert.deepEqual(Object.keys(r.rows[0]!).sort(), ["line", ...COLUMNS[kind].map((c) => c.key)].sort());
      assert.equal(r.rows[1]!.line, 3);
    }
  }
});

test("a file not in the template's shape is refused with plain words", () => {
  const unknown = readImportFile("customers", "Customer,Site,Colour\nA,B,C\n");
  assert.deepEqual(unknown, { ok: false, problem: 'Line 1: "Colour" isn\'t one of the template\'s columns. Use the template\'s first line.' });
  const missing = readImportFile("customers", "Customer,City\nA,B\n");
  assert.deepEqual(missing, { ok: false, problem: 'The file needs the column "Site". Use the template\'s first line.' });
  assert.equal(readImportFile("customers", "").ok, false);
  assert.equal(readImportFile("customers", "Customer,Site\n").ok, false);
  const extra = readImportFile("customers", "Customer,Site\nA,B,C\n");
  assert.deepEqual(extra, { ok: false, problem: "Line 2 has more values than the first line has columns. Check for an extra comma." });
});

test("columns can come in any order, header words ignoring case", () => {
  const r = readImportFile("customers", "site,CUSTOMER\nMain barn,Paris Plains Dairy\n");
  assert.ok(r.ok);
  if (r.ok) assert.deepEqual(r.rows, [{ line: 2, site: "Main barn", customer: "Paris Plains Dairy" }]);
});

// ------------------------------------------------------------------------------------- jobs

test("job badges, open statuses and the Job page address are jobs' own", async () => {
  const jobsRules = await import("../../jobs/ui/rules.ts");
  const jobsPaths = await import("../../jobs/ui/paths.ts");
  const { JOB_STATUS_BADGE, jobBadge, jobPath, OPEN_JOB_STATUSES } = await import("../ui/rules.ts");
  assert.deepEqual(JOB_STATUS_BADGE, jobsRules.STATUS_BADGE);
  for (const s of ["open", "scheduled", "done", "cancelled", "checked_out"]) assert.deepEqual(jobBadge(s), jobsRules.statusBadge(s));
  assert.equal(jobPath("a b/c"), jobsPaths.paths.job("a b/c"));
  assert.deepEqual([...OPEN_JOB_STATUSES], ["open", "scheduled", "checked_out"]);
  // The latest definition of the view: the newest migration that creates or replaces it.
  const sql = readFileSync(new URL("../db/migrations/20261209350000_customers_open_jobs_checked_out.sql", import.meta.url), "utf8");
  assert.match(sql, /status in \('open', 'scheduled', 'checked_out'\)/, "the view counts the same statuses as the screen says");
});

test("a job row's date: done date, else due date, never for a cancelled job", async () => {
  const { dayWords, jobWhen } = await import("../ui/rules.ts");
  const jobsData = readFileSync(new URL("../../jobs/ui/data.ts", import.meta.url), "utf8");
  assert.ok(jobsData.includes('toLocaleDateString("en-CA", { month: "short", day: "numeric", year: "numeric", timeZone: "UTC" })'),
    "dates are written the way jobs writes them");
  assert.equal(dayWords("2026-12-05"), "Dec 5, 2026");
  assert.equal(dayWords(null), "");
  assert.equal(jobWhen({ status: "done", due_on: "2026-12-01", done_on: "2026-12-03" }), "Done Dec 3, 2026");
  assert.equal(jobWhen({ status: "open", due_on: "2026-12-20", done_on: null }), "Due Dec 20, 2026");
  assert.equal(jobWhen({ status: "cancelled", due_on: "2026-12-20", done_on: null }), "");
  assert.equal(jobWhen({ status: "scheduled", due_on: null, done_on: null }), "");
});
// ------------------------------------------------------------------------------------- permissions (Phase 5 slice 5.1)

test("who can't change customers is told the database's words", async () => {
  const { cantChangeWords, isDatabaseMessage, SWITCHED_OFF } = await import("../ui/rules.ts");
  assert.equal(SWITCHED_OFF, "You can't change customers. Ask an admin to turn it on for you.");
  assert.equal(cantChangeWords("office"), SWITCHED_OFF);
  assert.equal(cantChangeWords("tech"), "Only an admin or office staff can change customers. Ask your admin.");
  assert.equal(cantChangeWords(null), "Only an admin or office staff can change customers. Ask your admin.");
  assert.ok(isDatabaseMessage(SWITCHED_OFF), "a refused save shows the switch words, not \"couldn't save\"");
  const sql = readFileSync(new URL("../db/migrations/20261219171600_customers_permission.sql", import.meta.url), "utf8");
  assert.ok(sql.includes("You can''t change customers. Ask an admin to turn it on for you."), "the database says the same words");
  assert.ok(sql.includes("foundation_caller_can('customers')"), "and asks the customers permission");
});