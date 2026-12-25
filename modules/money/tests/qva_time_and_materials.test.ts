// Overseer, 2026-12-24 (DECISIONS): Quoted vs actual on a time and materials job. A row with nothing
// quoted has a blank quoted and difference, never $0.00 or "over". With an estimate, the Total's quoted
// is the estimate and its difference compares against it.
import { test } from "node:test";
import assert from "node:assert/strict";
import { estimateWords, qvaRowShown, qvaTotal } from "../ui/rules.ts";

const row = (kind: string, quoted: number, actual: number | null, tm: { estimate: number | null } | null) => ({
  kind,
  quoted_cents: quoted,
  quoted_hours: kind === "labour" ? 0 : null,
  actual_cents: actual,
  actual_hours: kind === "labour" ? 2.5 : null,
  difference_cents: actual === null ? null : actual - quoted,
  time_and_materials: tm !== null,
  estimate_cents: tm?.estimate ?? null,
});
const job = (quoted: number[], actual: (number | null)[], tm: { estimate: number | null } | null) =>
  ["labour", "material", "outside", "permit", "other"].map((k, i) => row(k, quoted[i]!, actual[i]!, tm));
const nothing = [0, 0, 0, 0, 0];
const done = [30000, 30000, 99900, 18500, null];

test("a time and materials row with nothing quoted: quoted, hours and difference are blank, the actual stays", () => {
  const shown = qvaRowShown(row("labour", 0, 30000, { estimate: 333300 }));
  assert.equal(shown.quoted_cents, null);
  assert.equal(shown.quoted_hours, null);
  assert.equal(shown.difference_cents, null);
  assert.equal(shown.actual_cents, 30000);
  assert.equal(shown.actual_hours, 2.5);
});

test("a time and materials row with something quoted, and any set-price row, show as they are", () => {
  const quoted = row("outside", 50000, 99900, { estimate: 333300 });
  assert.deepEqual(qvaRowShown(quoted), quoted);
  const setPrice = row("permit", 0, 18500, null);
  assert.deepEqual(qvaRowShown(setPrice), setPrice);
});

test("with an estimate: the Total compares all the work against it", () => {
  const total = qvaTotal(job(nothing, done, { estimate: 333300 }));
  assert.deepEqual(total, { quoted: 333300, actual: 178400, difference: -154900, hidden: false, leftOut: [] });
});

test("an estimate with a change order for Other: Other has no actual, so it's left out and named", () => {
  const total = qvaTotal(job([0, 0, 0, 0, 50000], done, { estimate: 383300 }));
  assert.deepEqual(total, { quoted: 383300, actual: 178400, difference: -154900, hidden: false, leftOut: ["Other"] });
});

test("no estimate: nothing to compare, so the Total's quoted and difference are blank", () => {
  const total = qvaTotal(job(nothing, done, { estimate: null }));
  assert.deepEqual(total, { quoted: null, actual: 178400, difference: null, hidden: false, leftOut: [] });
});

test("no estimate, one row quoted: work nothing was quoted for is never counted as over", () => {
  const total = qvaTotal(job([0, 0, 50000, 0, 0], done, { estimate: null }));
  assert.deepEqual(total, { quoted: 50000, actual: 178400, difference: null, hidden: false, leftOut: [] });
});

test("no estimate, every row with work quoted: the difference is the rows' differences", () => {
  const total = qvaTotal(job([20000, 0, 100000, 0, 0], [30000, 0, 99900, 0, null], { estimate: null }));
  assert.deepEqual(total, { quoted: 120000, actual: 129900, difference: 9900, hidden: false, leftOut: [] });
});

test("a hidden row still blanks the Total's actual and difference; the estimate stays", () => {
  const total = qvaTotal(job(nothing, [30000, 30000, null, 18500, null], { estimate: 333300 }));
  assert.deepEqual(total, { quoted: 333300, actual: null, difference: null, hidden: true, leftOut: [] });
});

test("a set-price job with nothing quoted for a row: still over, as before", () => {
  const total = qvaTotal(job([30000, 30000, 100000, 0, 0], done, null));
  assert.deepEqual(total, { quoted: 160000, actual: 178400, difference: 18400, hidden: false, leftOut: [] });
});

test("the estimate's words, as the Job page's agreed total says them", () => {
  assert.equal(estimateWords(333300, "CAD"), "Estimate $3,333");
  assert.equal(estimateWords(333333, "CAD"), "Estimate $3,333.33");
});