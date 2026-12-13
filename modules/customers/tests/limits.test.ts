// customers: name length, phone shape and the Add customer error box (exploratory pass 2026-12-12,
// findings E10 and E14). Run: node --test modules/customers/tests/limits.test.ts
//
// The screens check the same things as the database, with the same words (checked here against
// the migration), so a 295-character name or "not a phone!!" never gets as far as Save.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import {
  checkCustomer,
  checkEquipment,
  checkPhone,
  checkSite,
  EMPTY_CUSTOMER,
  EMPTY_EQUIPMENT,
  EMPTY_SITE,
  FIELD_MESSAGES,
  isDatabaseMessage,
  NAME_MAX,
  saveProblems,
} from "../ui/rules.ts";

const migration = readFileSync(
  new URL("../db/migrations/20261212170000_customers_name_length_phone.sql", import.meta.url),
  "utf8",
);

test("the new words are the database's, word for word, and are shown as they come back", () => {
  assert.equal(FIELD_MESSAGES.nameLong, "Keep the name to 100 characters or fewer.");
  assert.equal(FIELD_MESSAGES.phone, "Phone looks like 519-555-0123.");
  for (const m of Object.values(FIELD_MESSAGES)) {
    assert.ok(migration.includes(m), `the migration says: ${m}`);
    assert.ok(isDatabaseMessage(m), `the screen shows the database's: ${m}`);
  }
  assert.ok(migration.includes(`<= ${NAME_MAX}`), "the database's limit is the screen's");
});

test("names: at most 100 characters, spaces around them not counted", () => {
  const long = "Explore Test Farm " + "A".repeat(277);
  assert.equal(long.length, 295);
  assert.equal(checkCustomer({ ...EMPTY_CUSTOMER, name: long }).name, FIELD_MESSAGES.nameLong);
  assert.equal(checkCustomer({ ...EMPTY_CUSTOMER, name: "A".repeat(101) }).name, FIELD_MESSAGES.nameLong);
  assert.equal(checkCustomer({ ...EMPTY_CUSTOMER, name: "A".repeat(100) }).name, null);
  assert.equal(checkCustomer({ ...EMPTY_CUSTOMER, name: `  ${"A".repeat(100)}  ` }).name, null);
  assert.equal(checkSite({ ...EMPTY_SITE, name: "S".repeat(101) }).name, FIELD_MESSAGES.nameLong);
  assert.equal(checkEquipment({ ...EMPTY_EQUIPMENT, name: "E".repeat(101) }).name, FIELD_MESSAGES.nameLong);
  assert.equal(checkCustomer({ ...EMPTY_CUSTOMER, name: "" }).name, "Add a name.", "empty still says Add a name.");
});

test("phone: 10 to 15 digits, the usual marks, an optional extension; empty is fine", () => {
  for (const bad of ["not a phone!!", "555-0123", "1234567890123456", "call Glen", "519-555-0123 ext", "519-555-O123"]) {
    assert.equal(checkPhone(bad), FIELD_MESSAGES.phone, `refused: ${bad}`);
  }
  for (const good of ["", "  ", "519-555-0123", "+1 (519) 555-0123", "519.555.0123 ext. 22", "5195550123 x4", "1-800-555-0199"]) {
    assert.equal(checkPhone(good), null, `fine: ${good}`);
  }
  assert.equal(checkCustomer({ ...EMPTY_CUSTOMER, name: "Glen's Garage", phone: "not a phone!!" }).phone, FIELD_MESSAGES.phone);
});

test("Add customer with nothing filled in says which name is missing (E14)", () => {
  const box = saveProblems([
    ["Customer", checkCustomer(EMPTY_CUSTOMER)],
    ["Site", checkSite(EMPTY_SITE)],
  ]);
  assert.deepEqual(box, ["Customer: Add a name.", "Site: Add a name."]);
});

test("one record on the form: the problems need no label", () => {
  assert.deepEqual(saveProblems([[null, checkSite(EMPTY_SITE)]]), ["Add a name."]);
  assert.deepEqual(
    saveProblems([[null, checkCustomer({ ...EMPTY_CUSTOMER, email: "glen@", phone: "x" })]]),
    ["Add a name.", "Phone looks like 519-555-0123.", "Email looks like name@example.com."],
  );
});
