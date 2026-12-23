// Slice 5.7: the to-buy list (SPEC, Derek 2026-12-23). Run: node --test modules/inventory/tests/slice_5_7.test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { BUY_MESSAGES, buyAddButton, buyByVendor, buyLineButtons, buyOpen, buyWhat, checkCame, isDatabaseMessage, SCREEN_WORDS } from "../ui/rules.ts";

const migrations = readdirSync(new URL("../db/migrations/", import.meta.url))
  .filter((f) => f.endsWith(".sql"))
  .map((f) => readFileSync(new URL(`../db/migrations/${f}`, import.meta.url), "utf8"))
  .join("\n");

test("Add: the people who may ask, while the work order is open or scheduled", () => {
  assert.equal(buyAddButton("open", true), true);
  assert.equal(buyAddButton("scheduled", true), true);
  assert.equal(buyAddButton("open", false), false, "not on it, not a planner");
  assert.equal(buyAddButton("done", true), false);
  assert.equal(buyAddButton("cancelled", true), false);
});

test("Mark ordered, Mark received, Cancel: only with buy, only before received", () => {
  assert.deepEqual(buyLineButtons("requested", true), { order: true, receive: true, cancel: true });
  assert.deepEqual(buyLineButtons("ordered", true), { order: false, receive: true, cancel: true });
  for (const s of ["received", "cancelled"]) assert.deepEqual(buyLineButtons(s, true), { order: false, receive: false, cancel: false });
  assert.deepEqual(buyLineButtons("requested", false), { order: false, receive: false, cancel: false }, "no buy");
});

test("how many came: blank is all of it; more than 0, whole units, no more than the line", () => {
  const bolts = { qty: 8, unit: "each", part_number: "AB-58" };
  assert.deepEqual(checkCame("", bolts), { qty: null, problem: null });
  assert.deepEqual(checkCame("5", bolts), { qty: 5, problem: null });
  assert.equal(checkCame("0", bolts).problem, "Enter more than 0.");
  assert.equal(checkCame("1.5", bolts).problem, "AB-58 is counted in whole units.");
  assert.equal(checkCame("9", bolts).problem, "Enter 8 or less.");
});

test("the To buy page: open lines only, by vendor A to Z, then No vendor yet", () => {
  const l = (id: string, vendor: string | null, status: string, job: number, wo: number) => ({
    id,
    vendor_id: vendor ? `v-${vendor}` : null,
    vendor_name: vendor,
    status,
    job_number: job,
    work_order_number: wo,
  });
  const groups = buyByVendor([
    l("a", "Brant Supply", "ordered", 1050, 5),
    l("b", null, "requested", 1050, 5),
    l("c", "Acme Fasteners", "ordered", 1051, 2),
    l("d", "Brant Supply", "requested", 1049, 3),
    l("e", "Brant Supply", "received", 1050, 5),
    l("f", null, "cancelled", 1050, 5),
  ]);
  assert.deepEqual(
    groups.map((g) => [g.name, g.lines.map((x) => x.id)]),
    [
      ["Acme Fasteners", ["c"]],
      ["Brant Supply", ["d", "a"]],
      [SCREEN_WORDS.noVendorYet, ["b"]],
    ],
  );
  assert.equal(buyOpen({ status: "received" }), false);
});

test("what a line is for: the part number and name, or the words", () => {
  assert.equal(buyWhat({ part_number: "AB-58", what: "Anchor bolt 5/8 in" }), "AB-58 Anchor bolt 5/8 in");
  assert.equal(buyWhat({ part_number: null, what: "Shims" }), "Shims");
});

test("the database's to-buy sentences are its own, shown as written, and in the migration", () => {
  for (const m of Object.values(BUY_MESSAGES)) {
    assert.equal(isDatabaseMessage(m), true, m);
    // The vendor sentence is customers' own (customers_check_vendor), sent by inventory_buy_order.
    if (m !== BUY_MESSAGES.vendor) assert.ok(migrations.includes(m.replaceAll("'", "''")), `in a migration: ${m}`);
  }
  assert.equal(isDatabaseMessage("Something else went wrong."), false);
});
