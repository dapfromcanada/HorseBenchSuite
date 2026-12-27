// Phase 5 exploratory pass fixes (overseer 2026-12-27, explore-phase5 #7, #8, #18, #21).
// Run: node --test modules/inventory/tests/explore_phase5.test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  checkCount,
  countedWords,
  isDatabaseMessage,
  listBadges,
  PERMISSION_MESSAGES,
  receivedWords,
  SCREEN_WORDS,
} from "../ui/rules.ts";

const part = { onHand: 18, reorder_level: 2, archived: false, warning: null as string | null };

test("#7: the Parts list shows Count this part when the view flags the part", () => {
  const flagged = { ...part, warning: "Count this part: stock went below zero." };
  assert.deepEqual(listBadges(flagged).map((b) => b.label), ["Count this part"]);
  assert.deepEqual(listBadges({ ...flagged, onHand: -3 }).map((b) => b.label), ["Out", "Count this part"]);
  assert.deepEqual(listBadges({ ...flagged, onHand: 1 }).map((b) => b.label), ["Low", "Count this part"]);
  assert.deepEqual(listBadges(part).map((b) => b.label), []);
  assert.deepEqual(listBadges({ ...part, archived: true, warning: flagged.warning }).map((b) => b.label), ["Archived"]);
});

test("#8: a count that matches a flagged location is saved (it clears the flag); unflagged it changes nothing", () => {
  assert.deepEqual(checkCount("18", 18, "each", "HYD-QC-08", "", true), { change: 0, reason: "", problem: null });
  assert.equal(checkCount("18", 18, "each", "HYD-QC-08", "x").problem, SCREEN_WORDS.sameCount);
  assert.equal(checkCount("18", 18, "each", "HYD-QC-08", "x", false).problem, SCREEN_WORDS.sameCount);
  // A count that changes stock still needs a reason, flagged or not.
  assert.equal(checkCount("17", 18, "each", "HYD-QC-08", "", true).problem, "Say why the count changed.");
});

test("#8: the words after a count", () => {
  assert.equal(countedWords(18, "each", "Shop", true), "Counted. 18 at Shop; the flag is cleared.");
  assert.equal(countedWords(170.5, "L", "Shop", false), "Counted. 170.5 L at Shop.");
});

test("#18: the words after a to-buy line is received", () => {
  assert.equal(receivedWords({ part_number: "BRG-22212", what: "Bearing", unit: "each", qty: 5 }, 3), "Received 3 of BRG-22212.");
  assert.equal(receivedWords({ part_number: "BRG-22212", what: "Bearing", unit: "each", qty: 5 }, null), "Received 5 of BRG-22212.");
  assert.equal(receivedWords({ part_number: null, what: "Grout", unit: "bag", qty: 2 }, null), "Received 2 bag of Grout.");
});

test("#21: a tech without the stock switch gets the switch sentence, which the screens know", () => {
  assert.equal(PERMISSION_MESSAGES.stockOff, "You can't change stock. Ask an admin to turn it on for you.");
  assert.equal(isDatabaseMessage(PERMISSION_MESSAGES.stockOff), true);
});