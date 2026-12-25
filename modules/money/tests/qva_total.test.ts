// Overseer, 2026-12-24 (DECISIONS): when any row's actual is hidden from the person, the Total's actual
// and difference are blank and the quoted total stays. A wrong number is worse than a blank.
import { test } from "node:test";
import assert from "node:assert/strict";
import { QVA_HIDDEN, qvaLeftOutWords, qvaTotal } from "../ui/rules.ts";

const row = (kind: string, quoted: number, actual: number | null, hours: number | null = null) => ({
  kind,
  quoted_cents: quoted,
  actual_cents: actual,
  actual_hours: hours,
  difference_cents: actual === null ? null : actual - quoted,
});
const all = [
  row("labour", 10000, 12000, 1),
  row("material", 5000, 4000),
  row("outside", 100000, 99900),
  row("permit", 10000, 20000),
  row("other", 7000, null),
];

test("nothing hidden: the difference leaves out Other (never an actual) and says so", () => {
  assert.deepEqual(qvaTotal(all), { quoted: 132000, actual: 135900, difference: 10900, hidden: false, leftOut: ["Other"] });
  assert.equal(qvaLeftOutWords(["Other"]), "The difference leaves out Other: no actual yet.");
});

test("Other not quoted: nothing is left out", () => {
  const rows = all.map((r) => (r.kind === "other" ? row("other", 0, null) : r));
  assert.deepEqual(qvaTotal(rows).leftOut, []);
});

for (const kind of ["labour", "material", "outside", "permit"]) {
  test(`${kind} hidden: no total actual or difference, the quoted total stays`, () => {
    const rows = all.map((r) => (r.kind === kind ? row(kind, r.quoted_cents, null) : r));
    assert.deepEqual(qvaTotal(rows), { quoted: 132000, actual: null, difference: null, hidden: true, leftOut: [] });
  });
}

test("labour hours with no hourly rate: not hidden, left out by name, several with commas", () => {
  const rows = all.map((r) => (r.kind === "labour" ? row("labour", 10000, null, 1) : r));
  const total = qvaTotal(rows);
  assert.deepEqual(total, { quoted: 132000, actual: 123900, difference: 8900, hidden: false, leftOut: ["Labour", "Other"] });
  assert.equal(qvaLeftOutWords(total.leftOut), "The difference leaves out Labour, Other: no actual yet.");
});

test("the approved words", () => {
  assert.equal(QVA_HIDDEN, "Some costs are hidden from you.");
});
