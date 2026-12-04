// The Business details screen's field checks (modules/foundation/ui/businessDetailsRules.ts).
// Run: node --test modules/foundation/tests/business_details.test.ts   (Node 24 runs .ts as is)
//
// Also checks that every message the screen shows is word for word the database's, so the screen
// and the database can never say different things about the same value.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import {
  checkAll,
  checkField,
  DATABASE_MESSAGES,
  EMPTY,
  fromRow,
  MESSAGES,
  PROVINCES,
  sameDetails,
  tidyPostalCode,
  tidyTaxNumber,
  toRow,
  type Details,
} from "../ui/businessDetailsRules.ts";

const GOOD: Details = {
  legalName: "Grand River Machine & Repair Ltd.",
  street: "120 Riverbend Rd",
  city: "Cambridge",
  province: "ON",
  postalCode: "N1R 0A1",
  phone: "519-555-0142",
  taxNumber: "123456789RT0001",
  notRegistered: false,
};

test("a complete, valid set of details has no problems", () => {
  assert.deepEqual(Object.values(checkAll(GOOD)), [null, null, null, null, null, null, null]);
});

test("an empty form lists every missing field with the setup list's words", () => {
  assert.deepEqual(Object.values(checkAll(EMPTY)), [
    "Add your legal business name.",
    "Add your street address.",
    "Add your city.",
    "Choose your province or territory.",
    "Add your postal code.",
    "Add your phone number.",
    "Enter your GST/HST number, or tick 'Not registered for GST/HST'.",
  ]);
});

test("province must be a Canadian province or territory", () => {
  assert.equal(PROVINCES.length, 13);
  assert.equal(checkField("province", { ...GOOD, province: "NY" }), "Province must be a Canadian province or territory.");
  assert.equal(checkField("province", { ...GOOD, province: "ab" }), null);
});

test("postal code looks like A1A 1A1", () => {
  for (const bad of ["12345", "N1R0A", "D1A 1A1", "W1A 1A1", "N1R 0A1 9"]) {
    assert.equal(checkField("postalCode", { ...GOOD, postalCode: bad }), "Postal code looks like A1A 1A1.", bad);
  }
  for (const good of ["N1R 0A1", "n1r0a1", " t4n 0a1 "]) {
    assert.equal(checkField("postalCode", { ...GOOD, postalCode: good }), null, good);
  }
  assert.equal(tidyPostalCode("n1r0a1"), "N1R 0A1");
});

test("GST/HST number looks like 123456789RT0001, unless not registered", () => {
  assert.equal(checkField("taxNumber", { ...GOOD, taxNumber: "12345RT0001" }), "GST/HST number looks like 123456789RT0001.");
  assert.equal(checkField("taxNumber", { ...GOOD, taxNumber: "" }),
    "Enter your GST/HST number, or tick 'Not registered for GST/HST'.");
  assert.equal(checkField("taxNumber", { ...GOOD, taxNumber: "", notRegistered: true }), null);
  assert.equal(checkField("taxNumber", { ...GOOD, taxNumber: "111222333 rt 0001" }), null);
  assert.equal(tidyTaxNumber("111222333 rt 0001"), "111222333RT0001");
});

test("saving: values tidied; 'not registered' saves no number", () => {
  assert.deepEqual(toRow({ ...GOOD, legalName: "  X Ltd. ", province: "on", postalCode: "n1r0a1" }), {
    legal_name: "X Ltd.", street: "120 Riverbend Rd", city: "Cambridge", province: "ON",
    postal_code: "N1R 0A1", phone: "519-555-0142", tax_registered: true, tax_number: "123456789RT0001",
  });
  const row = toRow({ ...GOOD, notRegistered: true });
  assert.equal(row.tax_registered, false);
  assert.equal(row.tax_number, null);
});

test("loading: nothing chosen yet shows the box unticked; a saved row round-trips", () => {
  const blank = fromRow({ legal_name: null, street: null, city: null, province: null, postal_code: null,
    phone: null, tax_number: null, tax_registered: null });
  assert.ok(sameDetails(blank, EMPTY));
  assert.ok(sameDetails(fromRow({ ...toRow(GOOD) }), GOOD));
});

test("every message is word for word the database's", () => {
  const sql = readFileSync(new URL("../db/migrations/20261205100000_modules_and_setup.sql", import.meta.url), "utf8");
  const words = [...Object.values(MESSAGES), ...DATABASE_MESSAGES.filter((m) => !m.startsWith("Only an admin"))];
  for (const m of words) {
    assert.ok(sql.includes(m.replaceAll("'", "''")), `the migration says: ${m}`);
  }
});
