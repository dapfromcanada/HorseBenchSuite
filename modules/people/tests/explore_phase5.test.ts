// The exploratory pass of 2026-12-27, people's part.
// #5: a certification type's name is 60 characters at most. #20: the page of someone whose invite
// was just cancelled says so. (#14, the page warning, needs a browser: tests/e2e.)
// Run: node --test modules/people/tests/explore_phase5.test.ts   (Node 24 runs .ts as is)
import assert from "node:assert/strict";
import { test } from "node:test";
import { missingPersonWords, noteCancelledInvite } from "../ui/cancelledInvites.ts";
import { checkKindName, isDatabaseMessage } from "../ui/peopleRules.ts";

const TOO_LONG = "Keep the name to 60 characters or fewer.";

test("#5: a name past 60 characters is refused on the form", () => {
  assert.equal(checkKindName("x".repeat(300), []), TOO_LONG);
  assert.equal(checkKindName("x".repeat(61), []), TOO_LONG);
  assert.equal(checkKindName("x".repeat(60), []), null);
  assert.equal(checkKindName(`  ${"x".repeat(60)}  `, []), null, "spaces around it don't count");
  assert.equal(checkKindName(String.fromCodePoint(0x1f527).repeat(60), []), null, "counted as the database counts: one each");
});

test("#5: the database's sentence is shown as it comes", () => {
  assert.equal(isDatabaseMessage(TOO_LONG), true);
});

test("#20: a cancelled invite says so; anyone else missing isn't in the business", () => {
  assert.equal(missingPersonWords("dana", "test-dup"), "This person isn't in your business.");
  noteCancelledInvite("dana", "test-dup");
  assert.equal(missingPersonWords("dana", "test-dup"), "This invite was cancelled.");
  assert.equal(missingPersonWords("dana", "someone-else"), "This person isn't in your business.");
  assert.equal(missingPersonWords("olive", "test-dup"), "This person isn't in your business.", "not for the next person signed in");
});
