// Parts' screen checks and words (modules/inventory/ui/rules.ts).
// Run: node --test modules/inventory/tests/rules.test.ts   (Node 24 runs .ts as is)
//
// Also checks that every database sentence the screens know is written word for word in the
// migration, so the screens and the database can never say different things.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { parseCsv } from "../../customers/ui/csv.ts";
import {
  checkCount,
  checkPart,
  checkQty,
  dateWords,
  filterParts,
  IMPORT_COLUMNS,
  IMPORT_MESSAGES,
  IMPORT_TEMPLATE,
  isDatabaseMessage,
  jobParts,
  jobPartsButtons,
  MESSAGES,
  moneyWords,
  moveQtyWords,
  parseMoney,
  partsFromRows,
  PRICE_MESSAGES,
  qtyWords,
  readPartsFile,
  SCREEN_WORDS,
  showsPrices,
  stockState,
  type JobMove,
  type StockRow,
} from "../ui/rules.ts";

const migration = readFileSync(new URL("../db/migrations/20261209500000_inventory_phase3.sql", import.meta.url), "utf8");

test("every fixed database sentence is in the migration, word for word", () => {
  for (const m of Object.values(MESSAGES)) {
    assert.ok(migration.includes(m.replace(/'/g, "''")), `not in the migration: ${m}`);
  }
});

test("the database's sentences with names are known; anything else is not", () => {
  for (const m of [
    "SK-220 is counted in whole units.",
    "Only 2 of SK-220 are in Shop.",
    "Only 1 of SK-220 is in Shop.",
    "Only 0 of SK-220 are on this job.",
    "Part number SK-220 is already used.",
    "Barcode 0623 is already used.",
    "SK-220 has history. Archive it instead.",
    "Shop has history. Archive it instead.",
    "This job is out on Tom Kowalczyk's tablet. Recall it first.",
    "Parts isn't turned on for this business.",
  ]) {
    assert.ok(isDatabaseMessage(m), m);
  }
  assert.equal(isDatabaseMessage('duplicate key value violates unique constraint "inventory_locations_name_key"'), false);
  assert.equal(isDatabaseMessage("permission denied for table inventory_moves"), false);
});

test("no screen sentence says Inventory (the word is Parts)", () => {
  for (const m of [...Object.values(MESSAGES), ...Object.values(SCREEN_WORDS)]) assert.ok(!/inventory/i.test(m), m);
});

test("money: cents to words and back", () => {
  assert.equal(moneyWords(6450), "64.50");
  assert.equal(moneyWords(925), "9.25");
  assert.equal(moneyWords(39900), "399.00");
  assert.equal(moneyWords(123456789), "1,234,567.89");
  assert.equal(moneyWords(0), "0.00");
  assert.equal(parseMoney("64.50"), 6450);
  assert.equal(parseMoney("$64.5"), 6450);
  assert.equal(parseMoney("64"), 6400);
  assert.equal(parseMoney("1,234.05"), 123405);
  assert.equal(parseMoney("-1"), null);
  assert.equal(parseMoney("6.456"), null);
  assert.equal(parseMoney("abc"), null);
});

test("quantities: whole units for each; litres can be part", () => {
  assert.equal(qtyWords(4, "L"), "4 L");
  assert.equal(qtyWords(12, "each"), "12");
  assert.equal(qtyWords(2.5, "m"), "2.5 m");
  assert.deepEqual(checkQty("1", "each", "SK-220"), { qty: 1, problem: null });
  assert.equal(checkQty("1.5", "each", "SK-220").problem, "SK-220 is counted in whole units.");
  assert.equal(checkQty("1.5", "L", "HYD-OIL-46").problem, null);
  assert.equal(checkQty("0", "L", "HYD-OIL-46").problem, "Enter more than 0.");
  assert.equal(checkQty("", "each", "SK-220").problem, "Enter more than 0.");
  assert.equal(checkQty("-2", "each", "SK-220").problem, "Enter more than 0.");
});

test("count: the change is counted minus on hand; needs a reason; same number is nothing", () => {
  assert.deepEqual(checkCount("10", 12, "each", "SK-220", " Shelf count "), { change: -2, reason: "Shelf count", problem: null });
  assert.equal(checkCount("14", 12, "each", "SK-220", "").problem, "Say why the count changed.");
  assert.equal(checkCount("12", 12, "each", "SK-220", "x").problem, SCREEN_WORDS.sameCount);
  assert.equal(checkCount("0", 3, "each", "SK-220", "Lost").change, -3);
  assert.equal(checkCount("-1", 3, "each", "SK-220", "x").problem, SCREEN_WORDS.counted);
  assert.equal(checkCount("2.5", 3, "each", "SK-220", "x").problem, "SK-220 is counted in whole units.");
  assert.equal(checkCount("170.5", 180, "L", "HYD-OIL-46", "Leak").change, -9.5);
});

test("the part form: required fields, money and reorder level", () => {
  const ok = checkPart({ partNumber: " SK-999 ", name: "Seal kit", category: "", unit: "each", cost: "34", price: "64.50", barcode: "", reorderLevel: "4" });
  assert.deepEqual(ok.row, {
    part_number: "SK-999",
    name: "Seal kit",
    category: null,
    unit: "each",
    cost_cents: 3400,
    price_cents: 6450,
    barcode: null,
    reorder_level: 4,
  });
  const bad = checkPart({ partNumber: " ", name: "", category: "", unit: "each", cost: "x", price: "-1", barcode: "", reorderLevel: "-1" });
  assert.equal(bad.row, null);
  assert.deepEqual(bad.problems, {
    partNumber: SCREEN_WORDS.partNumber,
    name: SCREEN_WORDS.name,
    cost: SCREEN_WORDS.money,
    price: SCREEN_WORDS.money,
    reorderLevel: SCREEN_WORDS.reorderLevel,
  });
  // Blank cost, price and level mean 0.
  assert.equal(checkPart({ partNumber: "A", name: "B", category: "", unit: "L", cost: "", price: "", barcode: "", reorderLevel: "" }).row?.price_cents, 0);
});

const row = (over: Partial<StockRow>): StockRow => ({
  id: "i1",
  part_number: "SK-220",
  name: "Seal kit, hydraulic pump SK-220",
  category: "seals",
  unit: "each",
  cost_cents: 3400,
  price_cents: 6450,
  currency: "CAD",
  barcode: null,
  reorder_level: 4,
  archived: false,
  location_id: "shop",
  location_name: "Shop",
  on_hand: 12,
  allocated: 0,
  low: false,
  warning: null,
  ...over,
});

test("parts from the view: added up over locations; the warning carried", () => {
  const parts = partsFromRows([
    row({ location_id: "van", location_name: "Van", on_hand: -1, allocated: 1, warning: MESSAGES.belowZero }),
    row({}),
    row({ id: "i2", part_number: "BRG-6204", location_id: null, location_name: null, on_hand: 0 }),
  ]);
  assert.deepEqual(parts.map((p) => p.part_number), ["BRG-6204", "SK-220"]);
  const sk = parts[1]!;
  assert.equal(sk.onHand, 11);
  assert.equal(sk.allocated, 1);
  assert.deepEqual(sk.places.map((p) => p.name), ["Shop", "Van"]);
  assert.equal(sk.warning, MESSAGES.belowZero);
  assert.deepEqual(parts[0]!.places, []);
});

test("Low and Out (the SPEC's low: on hand at or below the reorder level)", () => {
  assert.equal(stockState({ onHand: 0, reorder_level: 4 }), "out");
  assert.equal(stockState({ onHand: -2, reorder_level: 0 }), "out");
  assert.equal(stockState({ onHand: 2, reorder_level: 2 }), "low"); // BRG-22212: at the level
  assert.equal(stockState({ onHand: 4, reorder_level: 8 }), "low");
  assert.equal(stockState({ onHand: 12, reorder_level: 4 }), "ok");
});

test("the seed's 40 parts: 3 Out, 6 Low (5 under the level + 1 at it)", () => {
  type Seed = { rows: Array<{ client_id: string; stock: number; reorder_level: number }> };
  const seed = JSON.parse(readFileSync(new URL("../../../supabase/seed/data/parts.json", import.meta.url), "utf8")) as Seed;
  const gr = seed.rows.filter((r) => r.client_id.startsWith("d1"));
  assert.equal(gr.length, 40);
  const states = gr.map((r) => stockState({ onHand: r.stock, reorder_level: r.reorder_level }));
  assert.equal(states.filter((s) => s === "out").length, 3);
  assert.equal(states.filter((s) => s === "low").length, 6);
});

test("search: number, name or barcode; category; archived hidden; an exact scan first", () => {
  const parts = partsFromRows([
    row({}),
    row({ id: "i2", part_number: "SK-310", name: "Seal kit, cylinder", barcode: "0623" }),
    row({ id: "i3", part_number: "BRG-6204", name: "Ball bearing", category: "bearings", archived: true }),
  ]);
  const f = (search: string, category = "", showArchived = false) => filterParts(parts, { search, category, showArchived }).map((p) => p.part_number);
  assert.deepEqual(f(""), ["SK-220", "SK-310"]);
  assert.deepEqual(f("", "", true), ["BRG-6204", "SK-220", "SK-310"]);
  assert.deepEqual(f("cylinder"), ["SK-310"]);
  assert.deepEqual(f("0623"), ["SK-310"]);
  assert.deepEqual(f("sk-310"), ["SK-310"]);
  assert.deepEqual(f("seal"), ["SK-220", "SK-310"]);
  assert.deepEqual(f("", "bearings", true), ["BRG-6204"]);
  assert.deepEqual(f("SK-310 "), ["SK-310"]);
});

test("search: a category word alone doesn't match (the category filter does that)", () => {
  const parts = partsFromRows([
    row({ id: "c1", part_number: "ORK-M", name: "O-ring kit, metric", category: "seals" }),
    row({ id: "c2", part_number: "BRG-6204", name: "Ball bearing", category: "bearings" }),
  ]);
  const f = (search: string) => filterParts(parts, { search, category: "", showArchived: false }).map((p) => p.part_number);
  assert.deepEqual(f("seals"), []);
  assert.deepEqual(f("seal kit"), []);
  assert.deepEqual(f("bearings"), []);
  assert.deepEqual(f("bearing"), ["BRG-6204"]);
});

const move = (over: Partial<JobMove>): JobMove => ({
  job_id: "j",
  move_id: Math.random().toString(),
  kind: "allocate",
  item_id: "sk",
  part_number: "SK-220",
  name: "Seal kit",
  unit: "each",
  qty: 1,
  price_cents: null,
  currency: "CAD",
  location_id: "shop",
  location_name: "Shop",
  checkin_id: null,
  needs_review: false,
  at: "2026-12-09T10:00:00Z",
  ...over,
});

test("a job's parts: allocated, used with price, returned, still on the job; review apart", () => {
  const { parts, review } = jobParts([
    move({ qty: 3 }),
    move({ kind: "use", qty: 1, price_cents: 6450 }),
    move({ kind: "return", qty: 1 }),
    move({ item_id: "oil", part_number: "HYD-OIL-46", unit: "L", qty: 4 }),
    move({ item_id: "oil", part_number: "HYD-OIL-46", unit: "L", kind: "use", qty: 4, price_cents: 925 }),
    move({ item_id: "brg", part_number: "BRG-6204", kind: "use", qty: 2, price_cents: 1295, needs_review: true, location_id: null }),
  ]);
  assert.deepEqual(
    parts.map((p) => [p.partNumber, p.allocated, p.used, p.returned, p.holding, p.prices]),
    [
      ["HYD-OIL-46", 4, 4, 0, 0, [925]],
      ["SK-220", 3, 1, 1, 1, [6450]],
    ],
  );
  assert.deepEqual(review.map((m) => m.part_number), ["BRG-6204"]);
});

test("the Parts tab's buttons follow the job's status", () => {
  assert.deepEqual(jobPartsButtons("open", true, false), { add: true, ret: true, use: true });
  assert.deepEqual(jobPartsButtons("scheduled", true, false), { add: true, ret: true, use: true });
  assert.deepEqual(jobPartsButtons("done", true, false), { add: false, ret: true, use: true });
  assert.deepEqual(jobPartsButtons("checked_out", true, true), { add: false, ret: false, use: false });
  assert.deepEqual(jobPartsButtons("scheduled", true, true), { add: false, ret: false, use: false });
  assert.deepEqual(jobPartsButtons("cancelled", true, false), { add: false, ret: false, use: false });
  assert.deepEqual(jobPartsButtons("open", false, false), { add: false, ret: false, use: false });
});

test("history words", () => {
  assert.equal(moveQtyWords("receive", 12, "each"), "+12");
  assert.equal(moveQtyWords("count", -2, "each"), "-2");
  assert.equal(moveQtyWords("allocate", 4, "L"), "-4 L");
  assert.equal(moveQtyWords("return", 1, "each"), "+1");
  assert.equal(moveQtyWords("use", 1, "each"), "1");
  assert.equal(dateWords("2026-12-05"), "Dec 5, 2026");
});

const importMigration = readFileSync(new URL("../db/migrations/20261209600100_inventory_import.sql", import.meta.url), "utf8");

test("the import's sentences are the database's, word for word", () => {
  for (const m of Object.values(IMPORT_MESSAGES)) assert.ok(importMigration.includes(m.replace(/'/g, "''")), m);
  for (const m of [SCREEN_WORDS.partNumber, SCREEN_WORDS.name, SCREEN_WORDS.reorderLevel, MESSAGES.noLocation]) {
    assert.ok(importMigration.includes(m), m);
  }
});

test("the template reads back as two rows with every column", () => {
  const read = readPartsFile(parseCsv(IMPORT_TEMPLATE.text));
  assert.ok(read.ok);
  if (!read.ok) return;
  assert.equal(read.rows.length, 2);
  assert.deepEqual(read.rows[0], {
    line: 2,
    part_number: "SK-220",
    name: "Seal kit, hydraulic pump SK-220",
    category: "seals",
    unit: "each",
    cost: "34.00",
    price: "64.50",
    barcode: "",
    reorder_level: "4",
    on_hand: "12",
    location: "Shop",
  });
  assert.equal(IMPORT_TEMPLATE.text.split("\r\n")[0], IMPORT_COLUMNS.map((c) => c.header).join(","));
});

test("the import file: any column order and case; refuses a file that isn't the template's shape", () => {
  const read = readPartsFile(parseCsv("name,PART NUMBER\r\nBearing,BRG-1\r\n\r\nSeal,SEAL-1\r\n"));
  assert.ok(read.ok);
  if (read.ok) assert.deepEqual(read.rows, [{ line: 2, name: "Bearing", part_number: "BRG-1" }, { line: 4, name: "Seal", part_number: "SEAL-1" }]);
  const problem = (text: string) => {
    const r = readPartsFile(parseCsv(text));
    return r.ok ? null : r.problem;
  };
  assert.equal(problem(""), "The file is empty. Download the template, fill it in and try again.");
  assert.equal(problem("Part number,Name,Colour\r\n"), 'Line 1: "Colour" isn\'t one of the template\'s columns. Use the template\'s first line.');
  assert.equal(problem("Part number,Part number,Name\r\n"), 'Line 1: the column "Part number" is there twice.');
  assert.equal(problem("Name\r\nx\r\n"), 'The file needs the column "Part number". Use the template\'s first line.');
  assert.equal(problem("Unit\r\nx\r\n"), 'The file needs the columns "Part number" and "Name". Use the template\'s first line.');
  assert.equal(problem("Part number,Name\r\n"), "The file has no rows under its first line. Add one row per line.");
  assert.equal(problem("Part number,Name\r\nA,B,C\r\n"), "Line 2 has more values than the first line has columns. Check for an extra comma.");
  assert.equal(problem("Part number,Name\r\n" + "A,B\r\n".repeat(2001)), "A file can have at most 2000 rows. Split it into smaller files.");
});

test("the price switch: its sentence is the database's; no price column when the database gives none", () => {
  const prices = readFileSync(new URL("../db/migrations/20261210500000_inventory_prices.sql", import.meta.url), "utf8");
  for (const m of Object.values(PRICE_MESSAGES)) assert.ok(prices.includes(m), m);
  assert.ok(isDatabaseMessage(PRICE_MESSAGES.adminOnly));
  assert.equal(showsPrices([{ price_cents: null }, { price_cents: null }]), false);
  assert.equal(showsPrices([{ price_cents: null }, { price_cents: 0 }]), true);
  assert.equal(showsPrices([]), false);
});
