// Manufacturing's screen rules (slice 6.3). Run: node --test modules/manufacturing/tests/rules.test.ts
// Every sentence in MESSAGES must be word for word one the migration raises, so a refusal shows
// the database's own words; the bill's levels; quantities; the order filter; moving steps.

import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { test } from "node:test";
import {
  billRows,
  dateWords,
  filterOrders,
  isDatabaseMessage,
  MESSAGES,
  minutesProblem,
  moveStep,
  qtyProblem,
  qtyWords,
  stepNameProblem,
  stepsNotDone,
  type BomLine,
  type Product,
} from "../ui/rules.ts";

const migrations = readdirSync(new URL("../db/migrations/", import.meta.url))
  .filter((f) => f.endsWith(".sql"))
  .map((f) => readFileSync(new URL(`../db/migrations/${f}`, import.meta.url), "utf8"))
  .join("\n")
  .replaceAll("''", "'");

test("every message is the database's own sentence", () => {
  for (const [key, m] of Object.entries(MESSAGES)) {
    if (key === "addLocation") continue; // inventory's, passed through on finishing
    assert.ok(migrations.includes(m), `not in the migration: ${m}`);
  }
});

test("database sentences are recognised, others are not", () => {
  assert.ok(isDatabaseMessage(MESSAGES.loop));
  assert.ok(isDatabaseMessage("You can't finish this: FIN-B is short by 1."));
  assert.ok(isDatabaseMessage("You can't finish this: TUBE-25 is short by 0.5."));
  assert.ok(isDatabaseMessage("BOLT-M10 is counted in whole units."));
  assert.ok(!isDatabaseMessage("duplicate key value violates unique constraint"));
});

test("quantities: above 0, at most 3 decimals", () => {
  assert.equal(qtyProblem("2"), null);
  assert.equal(qtyProblem("2.125"), null);
  assert.equal(qtyProblem("0"), MESSAGES.qty);
  assert.equal(qtyProblem("-1"), MESSAGES.qty);
  assert.equal(qtyProblem("1.2345"), MESSAGES.qty);
  assert.equal(qtyProblem(""), MESSAGES.qty);
  assert.equal(qtyWords(4.25, "m"), "4.25 m");
  assert.equal(qtyWords("16.000", "each"), "16");
});

test("step names and minutes", () => {
  assert.equal(stepNameProblem(" Cut "), null);
  assert.equal(stepNameProblem("  "), MESSAGES.stepName);
  assert.equal(stepNameProblem("x".repeat(61)), MESSAGES.stepName);
  assert.equal(minutesProblem("15", true), null);
  assert.equal(minutesProblem("1.5", true), MESSAGES.minutes);
  assert.equal(minutesProblem("1.5", false), null);
  assert.equal(minutesProblem("-1", false), MESSAGES.minutes);
});

test("dates read like Dec 15, 2026", () => {
  assert.equal(dateWords("2026-12-15"), "Dec 15, 2026");
  assert.equal(dateWords(null), "");
});

test("a bill shows every level, with how many go into one", () => {
  const products: Product[] = [
    { id: "cart", part_id: "p-cart", archived_at: null, notes: null },
    { id: "frame", part_id: "p-frame", archived_at: null, notes: null },
  ];
  const lines: BomLine[] = [
    { id: "1", product_id: "cart", part_id: "p-frame", qty: 1, position: 1 },
    { id: "2", product_id: "cart", part_id: "p-wheel", qty: 4, position: 2 },
    { id: "3", product_id: "frame", part_id: "p-tube", qty: 4.5, position: 1 },
  ];
  const rows = billRows("cart", products, lines);
  assert.deepEqual(
    rows.map((r) => [r.line.id, r.level, r.made, r.perOne]),
    [
      ["1", 1, true, 1],
      ["3", 2, false, 4.5],
      ["2", 1, false, 4],
    ],
  );
});

test("orders filter: open by default", () => {
  const rows = [{ status: "planned" as const }, { status: "started" as const }, { status: "done" as const }, { status: "cancelled" as const }];
  assert.equal(filterOrders(rows, "").length, 2);
  assert.equal(filterOrders(rows, "done").length, 1);
  assert.equal(filterOrders(rows, "all").length, 4);
});

test("moving a step swaps it with its neighbour", () => {
  const steps = [
    { id: "a", position: 1 },
    { id: "b", position: 2 },
    { id: "c", position: 3 },
  ];
  assert.deepEqual(moveStep(steps, "b", -1), [
    { id: "b", position: 1 },
    { id: "a", position: 2 },
  ]);
  assert.equal(moveStep(steps, "a", -1), null);
  assert.equal(moveStep(steps, "c", 1), null);
});

test("finishing with steps not done: the database's words, or none", () => {
  assert.equal(stepsNotDone([{ done_at: "2027-01-01T10:00:00Z" }, { done_at: null }, { done_at: null }]), "2 of 3 steps aren't done.");
  assert.equal(stepsNotDone([{ done_at: "2027-01-01T10:00:00Z" }, { done_at: null }]), "1 of 2 steps isn't done.");
  assert.equal(stepsNotDone([{ done_at: "2027-01-01T10:00:00Z" }]), null);
  assert.equal(stepsNotDone([]), null);
  assert.ok(migrations.includes("format('%s of %s steps %s done.'"), "the database builds the same sentence");
  assert.ok(migrations.includes("'isn't' else 'aren't'"), "with isn't for one step");
});