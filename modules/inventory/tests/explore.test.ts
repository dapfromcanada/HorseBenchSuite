// Click-through findings 2026-12-12 (oversight/AUDIT_LOG.md "Exploratory pass 2026-12-12").
// Run: node --test modules/inventory/tests/explore.test.ts   (Node 24 runs .ts as is)
//
// E7: a price or cost too big for the database gave a raw PART-SAVE-22003. The form now stops it
//     with a plain sentence, and the database says the same sentence (db/tests/money_limit.sql).
// E8: two clicks in the same instant on Add part allocated twice. Saves now go one at a time.
// E14: a tech's Edit part showed an enabled form. partFormLocked says when it is read only.

import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { test } from "node:test";
import { checkPart, isDatabaseMessage, LIMIT_MESSAGES, MAX_MONEY_CENTS, OneAtATime, parseMoney, partFormLocked } from "../ui/rules.ts";

const BASE = { partNumber: "LIM-1", name: "Limit part", category: "", unit: "each", cost: "", price: "", barcode: "", reorderLevel: "" };

test("E7: a price or cost above 999,999.99 is stopped on the form, in plain words", () => {
  for (const field of ["price", "cost"] as const) {
    for (const typed of ["99999999999", "1000000", "1,000,000.00", "999999.991"]) {
      const c = checkPart({ ...BASE, [field]: typed });
      assert.equal(c.row, null, `${field} ${typed} must not be saved`);
      assert.ok(c.problems[field], `${field} ${typed} gets a problem`);
    }
    for (const big of ["99999999999", "1000000"]) {
      assert.equal(checkPart({ ...BASE, [field]: big }).problems[field], LIMIT_MESSAGES.moneyTooBig);
    }
    const ok = checkPart({ ...BASE, [field]: "999999.99" });
    assert.ok(ok.row, `${field} 999999.99 is allowed`);
    assert.equal(ok.row![`${field}_cents`], MAX_MONEY_CENTS);
  }
});

test("E7: the limit fits the database's integer columns", () => {
  assert.equal(MAX_MONEY_CENTS, 99_999_999);
  assert.ok(MAX_MONEY_CENTS <= 2_147_483_647);
  assert.equal(parseMoney("999999.99"), MAX_MONEY_CENTS);
});

test("E7: the database's sentence is known to the screens and written word for word in a migration", () => {
  assert.ok(isDatabaseMessage(LIMIT_MESSAGES.moneyTooBig));
  const dir = new URL("../db/migrations/", import.meta.url);
  const all = readdirSync(dir).filter((f) => f.endsWith(".sql")).map((f) => readFileSync(new URL(f, dir), "utf8")).join("\n");
  assert.ok(all.includes(LIMIT_MESSAGES.moneyTooBig), "not in any migration");
});

test("E8: two saves started in the same instant run once", async () => {
  const gate = new OneAtATime();
  let runs = 0;
  const save = async () => {
    runs += 1;
    await new Promise((r) => setTimeout(r, 20));
  };
  const both = await Promise.all([gate.run(save), gate.run(save)]);
  assert.equal(runs, 1, "the second click is ignored while the first save runs");
  assert.deepEqual(both, [true, false]);
  assert.equal(await gate.run(save), true, "after the first save ends, the next one runs");
  assert.equal(runs, 2);
});

test("E8: a save that fails still lets the next one run", async () => {
  const gate = new OneAtATime();
  await assert.rejects(gate.run(async () => { throw new Error("network"); }));
  let ran = false;
  assert.equal(await gate.run(async () => { ran = true; }), true);
  assert.ok(ran);
});

test("E14: the part form is read only for anyone who can't change stock", () => {
  assert.equal(partFormLocked(false), true);
  assert.equal(partFormLocked(true), false);
});
