// Slice 5.8: parts past the shelf, and Move stock (SPEC, Derek 2026-12-23). Run: node --test modules/inventory/tests/slice_5_8.test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import {
  canMoveStock,
  checkMove,
  historyLines,
  isDatabaseMessage,
  isShelfSentence,
  moveQtyWords,
  MOVE_WORDS,
  movedWords,
  SCREEN_WORDS,
  SHELF_MESSAGES,
} from "../ui/rules.ts";

const migrations = readdirSync(new URL("../db/migrations/", import.meta.url))
  .filter((f) => f.endsWith(".sql"))
  .map((f) => readFileSync(new URL(`../db/migrations/${f}`, import.meta.url), "utf8"))
  .join("\n");

test("Move stock's sentences are the database's, word for word, and shown as they are", () => {
  for (const m of Object.values(SHELF_MESSAGES)) {
    assert.ok(migrations.includes(m.replace(/'/g, "''")), `not in a migration: ${m}`);
    assert.equal(isDatabaseMessage(m), true, m);
  }
  assert.ok(migrations.includes("Saved. Count this part: %s now shows %s of %s."), "the shelf sentence is the database's");
});

test("the shelf sentence: a location below zero, with the part number", () => {
  assert.equal(isShelfSentence("Saved. Count this part: Shop now shows -2 of SK-220."), true);
  assert.equal(isShelfSentence("Saved. Count this part: Truck 2 now shows -0.5 of OIL-10."), true);
  assert.equal(isShelfSentence("Saved. Count this part: Shop now shows 2 of SK-220."), false, "not below zero");
  assert.equal(isShelfSentence("Count this part: stock went below zero."), false);
});

test("Move stock: the stock permission, never on an archived part", () => {
  assert.equal(canMoveStock({ archived: false, canStock: true }), true);
  assert.equal(canMoveStock({ archived: false, canStock: false }), false);
  assert.equal(canMoveStock({ archived: true, canStock: true }), false);
});

test("the Move stock dialog's checks", () => {
  assert.deepEqual(checkMove("4", "each", "SK-220", "shop", "truck"), { qty: 4 });
  assert.deepEqual(checkMove("2.5", "L", "OIL-10", "shop", "truck"), { qty: 2.5 });
  assert.equal(checkMove("4", "each", "SK-220", "shop", "shop").problem, "Pick a different location to move to.");
  assert.equal(checkMove("4", "each", "SK-220", "", "truck").problem, SCREEN_WORDS.chooseLocation);
  assert.equal(checkMove("4", "each", "SK-220", "shop", "").problem, SCREEN_WORDS.chooseLocation);
  assert.equal(checkMove("0", "each", "SK-220", "shop", "truck").problem, "Enter more than 0.");
  assert.equal(checkMove("1.5", "each", "SK-220", "shop", "truck").problem, "SK-220 is counted in whole units.");
});

test("History: one Move stock is one line, Moved 4 from Shop to Truck 2", () => {
  const names: Record<string, string> = { shop: "Shop", truck: "Truck 2" };
  const name = (id: string | null) => (id ? (names[id] ?? "") : "");
  const moves = [
    { id: "m3", kind: "move_in", qty: 4, location_id: "truck", transfer_id: "t1" },
    { id: "m2", kind: "move_out", qty: 4, location_id: "shop", transfer_id: "t1" },
    { id: "m1", kind: "receive", qty: 5, location_id: "shop", transfer_id: null },
    { id: "m0", kind: "move_in", qty: 1, location_id: "shop", transfer_id: "t-half" },
  ];
  const lines = historyLines(moves, name);
  assert.equal(lines.length, 3, "the pair is one line");
  assert.equal(lines[0].key, "t1");
  assert.deepEqual(lines[0].moved, { from: "Shop", to: "Truck 2" });
  assert.equal(movedWords(lines[0].move.qty, "each", lines[0].moved!.from, lines[0].moved!.to), "Moved 4 from Shop to Truck 2");
  assert.equal(lines[1].move.id, "m1");
  assert.equal(lines[1].moved, undefined);
  assert.equal(lines[2].moved, undefined, "a half on its own stays a line of its own");
  assert.equal(MOVE_WORDS[lines[2].move.kind], "Moved in");
  assert.equal(movedWords(2.5, "L", "Shop", "Truck 2"), "Moved 2.5 L from Shop to Truck 2");
});

test("a move's quantity as it changes on hand", () => {
  assert.equal(moveQtyWords("move_out", 4, "each"), "-4");
  assert.equal(moveQtyWords("move_in", 4, "each"), "+4");
});

test("no new sentence says Inventory (the word is Parts)", () => {
  for (const m of [...Object.values(SHELF_MESSAGES), SCREEN_WORDS.countThisPart, movedWords(1, "each", "A", "B")]) {
    assert.ok(!/inventory/i.test(m), m);
  }
});
