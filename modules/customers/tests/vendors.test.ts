// Vendors' screen checks (modules/customers/ui/rules.ts, Phase 5 slice 5.4).
// Run: node --test modules/customers/tests/vendors.test.ts   (Node 24 runs .ts as is)
//
// Also checks that every vendor message the screens show is the database's, word for word.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import {
  checkKind,
  checkVendor,
  duplicateVendor,
  EMPTY_VENDOR,
  isDatabaseMessage,
  kindLabel,
  VENDOR_KINDS,
  VENDOR_MESSAGES,
  vendorCantChangeWords,
  vendorRow,
} from "../ui/rules.ts";

const migration = readFileSync(new URL("../db/migrations/20261221030000_customers_vendors.sql", import.meta.url), "utf8");

test("the kinds are the database's five, in order", () => {
  assert.deepEqual(
    VENDOR_KINDS.map((k) => k.value),
    ["contractor", "supplier", "rental", "engineer", "other"],
  );
  assert.ok(migration.includes("check (kind in ('contractor', 'supplier', 'rental', 'engineer', 'other'))"));
  assert.equal(kindLabel("rental"), "Rental");
  assert.equal(checkKind(""), VENDOR_MESSAGES.kind);
  assert.equal(checkKind("plumber"), VENDOR_MESSAGES.kind);
  assert.equal(checkKind("engineer"), null);
});

test("every vendor message is the database's, word for word, and shown as is", () => {
  for (const m of Object.values(VENDOR_MESSAGES)) {
    assert.ok(migration.includes(m.replaceAll("'", "''")), `the migration says: ${m}`);
    assert.ok(isDatabaseMessage(m), `a refused save shows: ${m}`);
  }
  assert.equal(duplicateVendor("Bayview Concrete"), "There's already a vendor called Bayview Concrete.");
  assert.equal(duplicateVendor("Test Concrete Co."), "There's already a vendor called Test Concrete Co.");
  assert.ok(isDatabaseMessage(duplicateVendor("Bayview Concrete")));
  assert.ok(isDatabaseMessage("Bayview Concrete is archived. Bring it back first."));
});

test("who can't change vendors is told the database's words", () => {
  assert.equal(vendorCantChangeWords("office"), "You can't change vendors. Ask an admin to turn it on for you.");
  assert.equal(vendorCantChangeWords("tech"), "Only an admin or office staff can change vendors. Ask your admin.");
  assert.equal(vendorCantChangeWords(null), "Only an admin or office staff can change vendors. Ask your admin.");
});

test("the form checks name, kind, phone, email, province and postal code", () => {
  const empty = checkVendor(EMPTY_VENDOR);
  assert.equal(empty.name, "Add a name.");
  assert.equal(empty.kind, VENDOR_MESSAGES.kind);
  assert.equal(empty.phone, null);
  const bad = checkVendor({ ...EMPTY_VENDOR, name: "x".repeat(101), kind: "rental", phone: "12", email: "nope", province: "ZZ", postalCode: "12345" });
  assert.equal(bad.name, "Keep the name to 100 characters or fewer.");
  assert.equal(bad.kind, null);
  assert.equal(bad.phone, "Phone looks like 519-555-0123.");
  assert.equal(bad.email, "Email looks like name@example.com.");
  assert.equal(bad.province, "Province must be a Canadian province or territory.");
  assert.equal(bad.postalCode, "Postal code looks like A1A 1A1.");
  const good = checkVendor({ ...EMPTY_VENDOR, name: "Bayview Concrete", kind: "contractor", phone: "519-555-0171", province: "on", postalCode: "n3t5a1" });
  assert.deepEqual(Object.values(good).filter(Boolean), []);
});

test("the row to save: tidied, and account details only from someone who may see them", () => {
  const f = { ...EMPTY_VENDOR, name: " Bayview Concrete ", kind: "contractor", province: "on", postalCode: "n3t5a1", accountNumber: " BC-1 ", paymentTerms: "Net 30", notes: "" };
  const row = vendorRow(f, true);
  assert.equal(row.name, "Bayview Concrete");
  assert.equal(row.province, "ON");
  assert.equal(row.postal_code, "N3T 5A1");
  assert.equal(row.account_number, "BC-1");
  assert.equal(row.payment_terms, "Net 30");
  assert.equal(row.notes, null);
  const open = vendorRow(f, false);
  assert.ok(!("account_number" in open) && !("payment_terms" in open) && !("notes" in open),
    "a save without the permission never blanks the account details");
});
