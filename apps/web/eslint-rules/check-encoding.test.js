// Tests for scripts/check-encoding.mjs, plus the real check over apps/web/src and modules/*/ui.
import { test } from "node:test";
import assert from "node:assert/strict";
import { checkAll, problemsIn } from "../scripts/check-encoding.mjs";

test("plain UTF-8 with real punctuation passes", () => {
  assert.deepEqual(problemsIn(Buffer.from("<p>Loading\u2026 It\u2019s \u00e9t\u00e9 \u2014 ok</p>\n", "utf8")), []);
});

test("a byte-order mark fails", () => {
  const bytes = Buffer.concat([Buffer.from([0xef, 0xbb, 0xbf]), Buffer.from("import x;\n")]);
  assert.deepEqual(problemsIn(bytes), ["starts with a byte-order mark"]);
});

test("UTF-8 read as Windows-1252 and saved again fails", () => {
  // "Loading\u2026" garbled: the three bytes of \u2026 become \u00e2 \u20ac \u00a6.
  const garbled = Buffer.from("<p>Loading\u00e2\u20ac\u00a6</p>\n", "utf8");
  const found = problemsIn(garbled);
  assert.equal(found.length, 1);
  assert.match(found[0], /^line 1 has garbled text/);
  assert.equal(problemsIn(Buffer.from("caf\u00c3\u00a9\n", "utf8")).length, 1);
  assert.equal(problemsIn(Buffer.from("a\u00c2\u00a0b\n", "utf8")).length, 1);
  assert.equal(problemsIn(Buffer.from([0x61, 0xff, 0x0a])).length, 1); // not UTF-8 at all
});

test("no file under apps/web/src or modules/*/ui has a BOM or garbled text", () => {
  assert.deepEqual(checkAll(), []);
});
